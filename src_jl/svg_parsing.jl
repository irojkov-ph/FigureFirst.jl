# svg_parsing.jl — SVG loading and figurefirst annotation parsing

using LightXML

const FF_NS = "http://flyranch.github.io/figurefirst/"
const FF_PREFIX = "figurefirst:"
const INKSCAPE_NS = "http://www.inkscape.org/namespaces/inkscape"

# ---------------------------------------------------------------------------
# Low-level XML helpers
# ---------------------------------------------------------------------------

"""
    ff_attr(el, attr_name) -> String or nothing

Return the value of a `figurefirst:`-prefixed attribute on `el`, or `nothing`.
LightXML stores namespace-prefixed attributes as `prefix:localname` in the
attribute map, so we look for `"figurefirst:attr_name"` directly.
"""
function ff_attr(el::XMLElement, attr_name::String)
    v = attribute(el, "figurefirst:" * attr_name)
    return v === nothing ? attribute(el, attr_name) : v
end

"""
    inkscape_attr(el, attr_name) -> String or nothing
"""
function inkscape_attr(el::XMLElement, attr_name::String)
    v = attribute(el, "inkscape:" * attr_name)
    return v === nothing ? attribute(el, attr_name) : v
end


# ---------------------------------------------------------------------------
# SVG transform parsing
# ---------------------------------------------------------------------------

"""
    parse_transform(transform_str) -> AffineTransform (3×3)

Parse an SVG `transform` attribute string into a 3×3 affine matrix.
Supports `translate(tx[,ty])`, `scale(sx[,sy])`, and `matrix(a,b,c,d,e,f)`.
Multiple transforms are composed right-to-left (last applied first in SVG).
"""
function parse_transform(transform_str::String)::Matrix{Float64}
    result = identity_transform()
    # Split by closing paren to get individual transform tokens
    for m in eachmatch(r"(\w+)\s*\(([^)]+)\)", transform_str)
        name = m.captures[1]
        args = parse.(Float64, split(strip(m.captures[2]), r"[,\s]+"))
        T = identity_transform()
        if name == "translate"
            tx = args[1]
            ty = length(args) >= 2 ? args[2] : 0.0
            T[1, 3] = tx
            T[2, 3] = ty
        elseif name == "scale"
            sx = args[1]
            sy = length(args) >= 2 ? args[2] : sx
            T[1, 1] = sx
            T[2, 2] = sy
        elseif name == "matrix"
            # SVG matrix(a,b,c,d,e,f) →  [a c e; b d f; 0 0 1]
            a, b, c, d, e, f = args
            T = Float64[a c e; b d f; 0 0 1]
        end
        result = T * result
    end
    return result
end

"""
    apply_transform(T, x, y) -> (x′, y′)

Apply a 3×3 affine matrix to the point (x, y).
"""
function apply_transform(T::Matrix{Float64}, x::Float64, y::Float64)
    v = T * [x; y; 1.0]
    return v[1], v[2]
end


# ---------------------------------------------------------------------------
# viewBox parsing
# ---------------------------------------------------------------------------

"""
    parse_viewbox(vb_str) -> Vector{Float64}

Parse a `viewBox` attribute string of the form `"x y w h"`.
"""
function parse_viewbox(vb_str::String)::Vector{Float64}
    vals = parse.(Float64, split(strip(vb_str), r"[,\s]+"))
    length(vals) == 4 || error("Invalid viewBox: $vb_str")
    return vals
end

"""
    parse_mm(attr_str) -> Float64

Parse a physical dimension attribute like `"179.91664mm"` and return the
numeric value in mm.  Falls back to the raw number if no unit is present.
"""
function parse_mm(attr_str::String)::Float64
    m = match(r"([0-9.eE+-]+)\s*(mm|cm|in|px|pt)?", attr_str)
    m === nothing && error("Cannot parse dimension: $attr_str")
    val = parse(Float64, m.captures[1])
    unit = m.captures[2]
    if unit === nothing || unit == "mm"
        return val
    elseif unit == "cm"
        return val * 10.0
    elseif unit == "in"
        return val * 25.4
    elseif unit == "px"
        return val * (25.4 / 96.0)   # CSS default: 96 dpi
    elseif unit == "pt"
        return val * (25.4 / 72.0)
    end
    return val
end


# ---------------------------------------------------------------------------
# Core parsing
# ---------------------------------------------------------------------------

"""
    _is_ff_figure(el) -> Bool / String

Return the figurefirst figure name if `el` is a `<figurefirst:figure>` element,
otherwise `false`.
"""
function _ff_figure_name(el::XMLElement)
    name_attr = ff_attr(el, "name")
    if name_attr !== nothing && LightXML.name(el) == "figure"
        # The element's tag is "figure" under the figurefirst namespace
        return name_attr
    end
    # Some Inkscape versions store it as the full prefixed tag
    tag = LightXML.name(el)
    if tag == "figurefirst:figure"
        return ff_attr(el, "name")
    end
    return nothing
end

"""
    _ff_axis_name(el) -> String or nothing

If `el` is a `<figurefirst:axis>` child element, return its name.
"""
function _ff_axis_name(el::XMLElement)
    tag = LightXML.name(el)
    if tag == "axis" || tag == "figurefirst:axis"
        return ff_attr(el, "name")
    end
    return nothing
end

"""
    _find_ff_children(parent_el) -> (figure_names, axis_rects)

Recursively scan `parent_el` and its descendants to find:
- All `<figurefirst:figure>` elements (return their names)
- All `<rect>` elements that contain a `<figurefirst:axis>` child
  (return tuples of (rect_el, axis_name))
"""
function _find_ff_children(parent_el::XMLElement)
    figure_names = String[]
    axis_rects = Tuple{XMLElement, String}[]   # (rect, axis_name)
    _scan_for_ff!(parent_el, figure_names, axis_rects)
    return figure_names, axis_rects
end

function _scan_for_ff!(el::XMLElement, figure_names, axis_rects)
    for child in child_elements(el)
        tag = LightXML.name(child)
        # figurefirst:figure can appear as a standalone element
        fname = _ff_figure_name(child)
        if fname !== nothing
            push!(figure_names, fname)
            continue
        end
        # Axis is a child of rect
        if tag == "rect"
            for subchild in child_elements(child)
                aname = _ff_axis_name(subchild)
                if aname !== nothing
                    push!(axis_rects, (child, aname))
                end
            end
        else
            # recurse into groups etc.
            _scan_for_ff!(child, figure_names, axis_rects)
        end
    end
end


"""
    parse_layout!(layout::FigureLayout)

Traverse the loaded SVG document, find all `figurefirst:figure` and
`figurefirst:axis` annotations, and populate `layout.axes` and
`layout.figures`.

The coordinate convention follows the Python FigureFirst implementation:
- Coordinates are kept in SVG user units (the `viewBox` coordinate system).
- The `y` axis is NOT yet flipped; that conversion is done in `layout.jl`
  when positioning matplotlib axes (which use a bottom-left origin).
"""
function parse_layout!(layout::FigureLayout)
    empty!(layout.axes)
    empty!(layout.figures)

    r = root(layout.doc)
    figure_names = String[]
    _collect_figure_names!(r, figure_names)
    isempty(figure_names) && return layout

    # The SVG convention used by FigureFirst places one figure annotation in
    # the group containing its axis rectangles.  The initial Julia version
    # supports one figure per layout; the first declaration is authoritative.
    fig_name = first(figure_names)
    layout.figures[fig_name] = FFFigure(fig_name)
    _collect_axes!(layout, r, fig_name, identity_transform())
    return layout
end

function _collect_figure_names!(el::XMLElement, figure_names::Vector{String})
    fname = _ff_figure_name(el)
    fname !== nothing && push!(figure_names, fname)
    for child in child_elements(el)
        _collect_figure_names!(child, figure_names)
    end
end

function _collect_axes!(layout::FigureLayout, el::XMLElement,
                        fig_name::String, parent_transform::Matrix{Float64})
    t_str = attribute(el, "transform")
    T_el = t_str !== nothing ? parse_transform(t_str) : identity_transform()
    T = parent_transform * T_el

    tag = LightXML.name(el)

    if tag == "rect"
        for child in child_elements(el)
            axis_name = _ff_axis_name(child)
            axis_name === nothing && continue

            x = parse(Float64, something(attribute(el, "x"), "0"))
            y = parse(Float64, something(attribute(el, "y"), "0"))
            w = parse(Float64, something(attribute(el, "width"), "0"))
            h = parse(Float64, something(attribute(el, "height"), "0"))
            x1, y1 = apply_transform(T, x, y)
            x2, y2 = apply_transform(T, x + w, y + h)
            ffax = FFAxis(axis_name, fig_name, min(x1, x2), min(y1, y2),
                          abs(x2 - x1), abs(y2 - y1))
            push!(layout.figures[fig_name].axes, ffax)
            layout.axes[(fig_name, axis_name)] = ffax
        end
    end

    for child in child_elements(el)
        _collect_axes!(layout, child, fig_name, T)
    end
end

# Helper: convert `nothing` to a default string
something_or(default::String) = x -> (x === nothing ? default : x)


# ---------------------------------------------------------------------------
# Top-level SVG loader
# ---------------------------------------------------------------------------

"""
    load_svg(filename) -> (XMLDocument, Vector{Float64}, Float64, Float64)

Load an SVG file and return:
- the `XMLDocument`
- the `viewBox` as `[vx, vy, vw, vh]`
- the physical width in mm
- the physical height in mm
"""
function load_svg(filename::String)
    doc = parse_file(filename)
    r = root(doc)

    vb_str = attribute(r, "viewBox")
    viewbox = vb_str !== nothing ? parse_viewbox(vb_str) : [0.0, 0.0, 1.0, 1.0]

    w_str = attribute(r, "width")
    h_str = attribute(r, "height")
    svg_w = w_str !== nothing ? parse_mm(w_str) : viewbox[3]
    svg_h = h_str !== nothing ? parse_mm(h_str) : viewbox[4]

    return doc, viewbox, svg_w, svg_h
end
