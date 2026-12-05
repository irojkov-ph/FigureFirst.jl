function FigureLayout(filename::AbstractString; hide_layers=String[], dpi::Real=300)
    isfinite(dpi) && dpi > 0 || throw(ArgumentError("dpi must be positive and finite"))
    doc = parse_file(filename)
    try
        svg = root(doc)
        LightXML.name(svg) == "svg" || throw(ArgumentError("expected an SVG document"))
        box, w, h, mm_per_unit = _page_geometry(svg)
        layout = FigureLayout(filename, doc, box, w, h, mm_per_unit,
                              Dict{SlotKey,FigureSlot}(),
                              WeakKeyDict{Plots.Plot,FigureSlot}(),
                              collect(String, hide_layers), dpi)
        _collect_slots!(layout, svg, nothing)
        finalizer(free, doc)
        return layout
    catch
        free(doc)
        rethrow()
    end
end

function _slot_pixels(layout, slot)
    sx, sy = layout.mm_per_unit
    t = slot.transform
    w = slot.width * hypot(sx * t[1, 1], sy * t[2, 1])
    h = slot.height * hypot(sx * t[1, 2], sy * t[2, 2])
    all(isfinite, (w, h)) && t[1, 1]*t[2, 2] != t[1, 2]*t[2, 1] ||
        throw(ArgumentError("layout rectangle has a degenerate transform"))
    return max(1, round(Int, w / 25.4 * layout.dpi)),
           max(1, round(Int, h / 25.4 * layout.dpi))
end

_is_layer(group) = inkscape_attr(group, "groupmode") == "layer"

function _matching_groups(predicate, parent; outermost=false)
    matches = XMLElement[]
    function visit(el)
        for group in child_elements(el)
            LightXML.name(group) == "g" || continue
            if predicate(group)
                push!(matches, group)
                outermost && continue
            end
            visit(group)
        end
    end
    visit(parent)
    return matches
end

function _find_layer(doc, ::Nothing)
    # SVG paints later siblings on top. A sublayer belongs to its outermost layer.
    layers = _matching_groups(_is_layer, root(doc); outermost=true)
    return isempty(layers) ? nothing : last(layers)
end

function _find_layer(doc, layer_name::AbstractString)
    layers = _matching_groups(root(doc)) do group
        _is_layer(group) && inkscape_attr(group, "label") == layer_name
    end
    if isempty(layers)
        # Older FigureFirst templates can mark an ordinary group as a target.
        layers = _matching_groups(group -> _annotation_name(group, "targetlayer") == layer_name,
                                  root(doc))
    end
    length(layers) > 1 && throw(ArgumentError(
        "Layer name '$layer_name' is ambiguous ($(length(layers)) matching layers)"))
    return isempty(layers) ? nothing : only(layers)
end

function _set_layer_display!(layout, layer_name, display)
    layer = _find_layer(layout.doc, layer_name)
    if isnothing(layer)
        @warn "Layer '$layer_name' not found"
        return layout
    end
    style = something(attribute(layer, "style"), "")
    # Retain all other Inkscape style declarations and override display
    # presentation attributes through the layer's inline style.
    declarations = split(style, ';'; keepempty=false)
    filter!(s -> !occursin(r"^\s*display\s*:"i, s), declarations)
    set_attribute(layer, "style", join([declarations; "display:$display"], ";"))
    return layout
end

"""Hide an Inkscape layer by label or FigureFirst target name."""
hide_layer!(layout::FigureLayout, name::AbstractString) = _set_layer_display!(layout, name, "none")

"""Show an Inkscape layer by label or FigureFirst target name."""
show_layer!(layout::FigureLayout, name::AbstractString) = _set_layer_display!(layout, name, "inline")
