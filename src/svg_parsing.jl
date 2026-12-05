const FF_NS = "http://flyranch.github.io/figurefirst/"
const INKSCAPE_NS = "http://www.inkscape.org/namespaces/inkscape"
const MM_PER_PX = 25.4 / 96

# LightXML's attribute() uses xmlGetProp, which can match any namespace.
# Use the namespace URI so aliases chosen by the SVG author work as well.
function _ns_attribute(el::XMLElement, name, uri)
    ptr = ccall((:xmlGetNsProp, LightXML.libxml2), Ptr{UInt8},
                (Ptr{Cvoid}, Cstring, Cstring), el.node.ptr, name, uri)
    return ptr == C_NULL ? nothing : LightXML._xcopystr(ptr)
end

inkscape_attr(el, name) = _ns_attribute(el, name, INKSCAPE_NS)

# Public leading fields of libxml2's xmlNs. LightXML exposes the xmlNode
# namespace pointer, but doesn't provide an accessor for its URI.
struct _XMLNamespace
    next::Ptr{Cvoid}
    type::Cint
    href::Cstring
end

function _ff_element(el, tag)
    LightXML.name(el) == tag || return false
    ns = el.node._struct.ns
    ns == C_NULL && return false
    return unsafe_string(unsafe_load(Ptr{_XMLNamespace}(ns)).href) == FF_NS
end

function _annotation_name(parent, tag)
    for child in child_elements(parent)
        if _ff_element(child, tag)
            value = _ns_attribute(child, "name", FF_NS)
            return isnothing(value) ? _ns_attribute(child, "name", C_NULL) : value
        end
    end
    return nothing
end

function parse_viewbox(value)
    dims = parse.(Float64, split(strip(value), r"[\s,]+"))
    length(dims) == 4 && all(isfinite, dims) && dims[3] > 0 && dims[4] > 0 ||
        throw(ArgumentError("invalid SVG viewBox '$value'"))
    return dims
end

const MM_PER_UNIT = Dict("" => MM_PER_PX, "px" => MM_PER_PX, "mm" => 1.0,
                         "cm" => 10.0, "in" => 25.4, "pt" => 25.4 / 72,
                         "pc" => 25.4 / 6, "Q" => 0.25)

function parse_mm(value)
    m = match(r"^([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)\s*([A-Za-z]*)$", strip(value))
    if isnothing(m) || !haskey(MM_PER_UNIT, m.captures[2])
        throw(ArgumentError("expected an absolute SVG length, got '$value'"))
    end
    return parse(Float64, m.captures[1]) * MM_PER_UNIT[m.captures[2]]
end

function _page_geometry(svg)
    vb = attribute(svg, "viewBox")
    width = attribute(svg, "width")
    height = attribute(svg, "height")
    w = isnothing(width) ? nothing : parse_mm(width)
    h = isnothing(height) ? nothing : parse_mm(height)
    if isnothing(vb)
        w = something(w, 300 * MM_PER_PX)
        h = something(h, 150 * MM_PER_PX)
        box = [0.0, 0.0, w / MM_PER_PX, h / MM_PER_PX]
    else
        box = parse_viewbox(vb)
        # A single physical dimension plus the viewBox determines the other.
        # With only a viewBox, one user unit corresponds to one CSS pixel.
        if isnothing(w)
            w = isnothing(h) ? box[3] * MM_PER_PX : h * box[3] / box[4]
        end
        h = something(h, w * box[4] / box[3])
    end
    all(v -> isfinite(v) && v > 0, (w, h)) ||
        throw(ArgumentError("the SVG page dimensions must be positive and finite"))
    sx, sy = w / box[3], h / box[4]
    aspect = split(something(attribute(svg, "preserveAspectRatio"), "xMidYMid meet"))
    if !("none" in aspect)
        scale = "slice" in aspect ? max(sx, sy) : min(sx, sy)
        sx, sy = scale, scale
    end
    return box, w, h, (sx, sy)
end

identity_transform() = Float64[1 0 0; 0 1 0; 0 0 1]

function _transform_matrix(kind, args)
    n = length(args)
    if kind == "translate" && n in (1, 2)
        return Float64[1 0 args[1]; 0 1 (n == 2 ? args[2] : 0); 0 0 1]
    elseif kind == "scale" && n in (1, 2)
        return Float64[args[1] 0 0; 0 args[end] 0; 0 0 1]
    elseif kind == "matrix" && n == 6
        a, b, c, d, e, f = args
        return Float64[a c e; b d f; 0 0 1]
    elseif kind == "rotate" && n in (1, 3)
        s, c = sind(args[1]), cosd(args[1])
        x, y = n == 3 ? (args[2], args[3]) : (0.0, 0.0)
        return [c -s (1-c)*x+s*y; s c (1-c)*y-s*x; 0 0 1]
    elseif kind == "skewX" && n == 1
        return Float64[1 tand(args[1]) 0; 0 1 0; 0 0 1]
    elseif kind == "skewY" && n == 1
        return Float64[1 0 0; tand(args[1]) 1 0; 0 0 1]
    end
    throw(ArgumentError("invalid SVG transform '$kind' with $n arguments"))
end

function parse_transform(value)
    matrix = identity_transform()
    remaining = strip(value)
    while !isempty(remaining)
        m = match(r"^([A-Za-z]+)\s*\(([^()]*)\)[\s,]*", remaining)
        isnothing(m) && throw(ArgumentError("invalid SVG transform '$value'"))
        args = parse.(Float64, split(strip(m.captures[2]), r"[\s,]+"))
        matrix = matrix * _transform_matrix(m.captures[1], args)
        remaining = SubString(remaining, nextind(remaining, lastindex(m.match)))
    end
    return matrix
end

# Compute the same cumulative transform for guide rectangles and target layers.
function _layer_transform(el::XMLElement)
    matrix = identity_transform()
    node = XMLNode(el.node.ptr)
    while is_elementnode(node)
        t = attribute(XMLElement(node), "transform")
        if !isnothing(t)
            matrix = parse_transform(t) * matrix
        end
        node = XMLNode(node._struct.parent)
    end
    return matrix
end

function _rect_length(rect, name, extent)
    raw = attribute(rect, name)
    isnothing(raw) && return 0.0
    value = strip(raw)
    if endswith(value, "%")
        return parse(Float64, chop(value)) / 100 * extent
    end
    # SVG length attributes use local user units (1px = 1 user unit).
    n = tryparse(Float64, value)
    return isnothing(n) ? parse_mm(value) / MM_PER_PX : n
end

function _collect_slots!(layout, el, figure_name)
    tag = LightXML.name(el)
    if tag == "g" || tag == "svg"
        annotated = _annotation_name(el, "figure")
        name = isnothing(annotated) ? figure_name : annotated
        for child in child_elements(el)
            _collect_slots!(layout, child, name)
        end
    elseif tag == "rect"
        name = _annotation_name(el, "axis")
        isnothing(name) && return
        key = isnothing(figure_name) ? name : (figure_name, name)
        haskey(layout.slots, key) && throw(ArgumentError("duplicate layout rectangle $key"))
        # Percentage lengths refer to the viewport expressed in user units.
        vw = layout.svg_width_mm / layout.mm_per_unit[1]
        vh = layout.svg_height_mm / layout.mm_per_unit[2]
        x, y = _rect_length(el, "x", vw), _rect_length(el, "y", vh)
        w, h = _rect_length(el, "width", vw), _rect_length(el, "height", vh)
        all(isfinite, (x, y, w, h)) && w > 0 && h > 0 ||
            throw(ArgumentError("invalid dimensions for layout rectangle $key"))
        layout.slots[key] = FigureSlot(x, y, w, h, _layer_transform(el))
    end
    return
end
