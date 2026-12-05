function _resolve_slot(layout, name::AbstractString)
    slot = nothing
    for (key, candidate) in layout.slots
        axis_name = key isa Tuple ? last(key) : key
        axis_name == name || continue
        isnothing(slot) || throw(ArgumentError(
            "Multiple rectangles are named '$name'. Use (figure_name, rectangle_name) or give the rectangles unique names."))
        slot = candidate
    end
    isnothing(slot) && throw(KeyError(name))
    return slot
end

function _resolve_slot(layout, key::Tuple{AbstractString,AbstractString})
    haskey(layout.slots, key) && return layout.slots[key]
    figure, name = key
    # "fig" is the conventional figure name; "none" was the ungrouped
    # key in older layouts. Explicit figure groups take precedence above.
    if figure in ("fig", "none") && haskey(layout.slots, name)
        return layout.slots[name]
    end
    throw(KeyError(key))
end

"""
    set_size_according_layout!(p, layout, rectangle_name; fit=:plotarea)
    set_size_according_layout!(p, layout, (figure_name, rectangle_name); fit=:plotarea)

By default, fit the data area of a single Cartesian 2D GR subplot to the
named `figurefirst:axis` rectangle.
Labels, titles, and outside legends may extend beyond the guide. A fixed
aspect ratio must be compatible with the guide and the axis limits.
Use `fit=:figure` to fit the entire canvas, including margins and all subplots.
The rectangle's physical size and layout DPI determine the pixel dimensions.
When several figure groups use the same rectangle name, select one with the
tuple form. Return `p` and remember its rectangle and fit mode for
`append_figure_to_layer!`.
"""
function set_size_according_layout!(p::Plots.Plot, layout::FigureLayout, rectangle_id; fit=:plotarea)
    fit === :figure || fit === :plotarea || throw(ArgumentError("fit must be :figure or :plotarea"))
    slot = _resolve_slot(layout, rectangle_id)
    size = _slot_pixels(layout, slot)
    if fit === :plotarea
        fitted, _ = _fit_plotarea(p, size, layout.dpi)
        size = fitted[:size]
    end
    Plots.plot!(p; size, dpi=layout.dpi)
    layout.plot_targets[p] = PlotTarget(slot, fit)
    return p
end

"""Render a Plots.jl plot to an SVG string using the plot's backend."""
to_svg_buffer(p::Plots.Plot) = sprint(show, MIME"image/svg+xml"(), p)

function _transparent_plot(p::Plots.Plot)
    # Render a separate plot so later interactive displays and exports retain
    # the caller's colors, including backgrounds inherited from a theme.
    rendered = deepcopy(p)
    clear = Plots.plot_color(:transparent)
    rendered[:background_color] = clear
    rendered[:background_color_outside] = clear
    for subplot in rendered.subplots
        Plots.attr!(subplot; background_color_subplot=clear, background_color_inside=clear,
                    background_color_legend=clear)
    end
    return rendered
end

# LightXML does not wrap the namespace-aware constructor or cross-document
# copy operation. Keep those calls next to the ownership/namespace decisions.
function _svg_child(parent::XMLElement, tag)
    ptr = ccall((:xmlNewChild, LightXML.libxml2), LightXML.Xptr,
                (Ptr{Cvoid}, Ptr{Cvoid}, Cstring, Ptr{Cvoid}),
                parent.node.ptr, C_NULL, tag, C_NULL)
    return XMLElement(ptr)
end

function _set_ns_attribute(el, ns, key, val)
    ccall((:xmlSetNsProp, LightXML.libxml2), Ptr{Cvoid},
          (Ptr{Cvoid}, Ptr{Cvoid}, Cstring, Cstring), el.node.ptr, ns, key, val)
end

"""Clear the named layer's artwork, keeping its FigureFirst target-layer marker."""
function clear_fflayer!(layout::FigureLayout, layer_name::AbstractString)
    layer = _find_layer(layout.doc, layer_name)
    if isnothing(layer)
        @warn "Layer not found: $layer_name"
        return layout
    end
    for child in child_elements(layer)
        _ff_element(child, "targetlayer") && continue
        unlink(child)
        free(child)
    end
    return layout
end

function _visit_elements(f, el)
    f(el)
    for child in child_elements(el)
        _visit_elements(f, child)
    end
end

function _svg_ids(svg)
    ids = Set{String}()
    _visit_elements(svg) do el
        id = attribute(el, "id")
        isnothing(id) || push!(ids, id)
    end
    return ids
end

const _LOCAL_URL = r"""url\(\s*['"]?#([^\s)'"]+)['"]?\s*\)"""

function _prefix_urls(value, ids, prefix)
    occursin("url(", value) || return value
    replace(value, _LOCAL_URL => function (url)
        id = only(match(_LOCAL_URL, url).captures)
        return id in ids ? "url(#$prefix$id)" : url
    end)
end

# Clip paths, markers and glyph definitions commonly have the same IDs on
# successive renders. Rewrite references before inserting a new plot.
function _isolate_ids!(svg, dest)
    ids = _svg_ids(svg)
    isempty(ids) && return
    existing = _svg_ids(dest)
    n = 1
    while any(id -> startswith(id, "figurefirst-$n-"), existing)
        n += 1
    end
    prefix = "figurefirst-$n-"
    _visit_elements(svg) do el
        for attr in attributes(el)
            key, value = LightXML.name(attr), LightXML.value(attr)
            replacement = if key == "id"
                prefix * value
            elseif key == "href" && startswith(value, "#") && value[2:end] in ids
                "#" * prefix * value[2:end]
            elseif key in ("aria-labelledby", "aria-describedby")
                join((id in ids ? prefix * id : id for id in split(value)), ' ')
            else
                _prefix_urls(value, ids, prefix)
            end
            replacement == value || _set_ns_attribute(el, attr._struct.ns, key, replacement)
        end
        if LightXML.name(el) == "style"
            css = content(el)
            # ID selectors occur before the opening brace of a CSS rule.
            renamed = replace(_prefix_urls(css, ids, prefix), r"[^{}]+(?=\{)" =>
                selector -> replace(selector, r"#[\w-]+" =>
                    ref -> ref[2:end] in ids ? "#" * prefix * ref[2:end] : ref))
            if css != renamed
                set_content(el, "")
                add_text(el, renamed)
            end
        end
    end
end

function _svg_viewbox!(svg, p)
    viewbox = attribute(svg, "viewBox")
    isnothing(viewbox) || return parse_viewbox(viewbox)
    # Backends may emit only absolute dimensions. SVG's intrinsic user
    # coordinate system is in CSS pixels (96 per inch) in that case.
    w, h = map(("width", "height"), p[:size]) do key, fallback
        dimension = attribute(svg, key)
        isnothing(dimension) ? fallback : parse_mm(dimension) / MM_PER_PX
    end
    set_attribute(svg, "viewBox", "0 0 $w $h")
    return (0.0, 0.0, w, h)
end

function _place_svg!(svg, slot, p, area)
    canvas = _svg_viewbox!(svg, p)
    # Inkscape measures nested SVG content in its parent's coordinate system.
    # Give the nested viewport an identity mapping and put the physical scale
    # on an ordinary SVG group, which both Inkscape and SVG renderers honor.
    set_attributes(svg; x=canvas[1], y=canvas[2], width=canvas[3], height=canvas[4])
    vx, vy, w, h = isnothing(area) ? canvas : area
    sx, sy = slot.width / w, slot.height / h
    return [sx 0 (slot.x - sx*vx); 0 sy (slot.y - sy*vy); 0 0 1]
end

"""
    append_figure_to_layer!(layout, p[, layer_name])
    append_figure_to_layer!(layout, p; layer_name=nothing)

Render `p` as SVG and insert it at the rectangle selected by
`set_size_according_layout!`. Without a name, append to the topmost Inkscape
layer. A name selects a unique Inkscape layer label, with legacy FigureFirst
target-layer names as a fallback. A missing or ambiguous destination raises
an `ArgumentError`. Return `layout`.
"""
append_figure_to_layer!(layout::FigureLayout, p::Plots.Plot; layer_name=nothing) =
    append_figure_to_layer!(layout, p, layer_name)

function append_figure_to_layer!(layout::FigureLayout, p::Plots.Plot,
                                 layer_name::Union{AbstractString,Nothing})
    target = get(layout.plot_targets, p, nothing)
    isnothing(target) && throw(ArgumentError(
        "Call set_size_according_layout!(p, layout, rectangle_name) before appending this plot"))
    layer = _find_layer(layout.doc, layer_name)
    if isnothing(layer)
        message = isnothing(layer_name) ? "The SVG has no Inkscape layers" : "Layer '$layer_name' not found"
        throw(ArgumentError(message))
    end
    slot = target.slot
    if target.fit === :plotarea
        # Labels, legends or series may have changed since sizing.
        fitted, area = _fit_plotarea(p, _slot_pixels(layout, slot), layout.dpi)
    else
        fitted, area = _transparent_plot(p), nothing
    end
    rendered = parse_string(to_svg_buffer(fitted))
    try
        svg = root(rendered)
        _isolate_ids!(svg, root(layout.doc))
        placement = _place_svg!(svg, slot, fitted, area)

        transform = (_layer_transform(layer) \ slot.transform) * placement
        parent = layer
        if !isone(transform)
            parent = _svg_child(layer, "g")
            values = (transform[1,1], transform[2,1], transform[1,2],
                      transform[2,2], transform[1,3], transform[2,3])
            set_attribute(parent, "transform", "matrix($(join(values, ' ')))")
        end
        # The deep copy owns its namespace declarations in the layout document,
        # including xlink:href on referenced glyphs and embedded images.
        ptr = ccall((:xmlDocCopyNode, LightXML.libxml2), LightXML.Xptr,
                    (Ptr{Cvoid}, Ptr{Cvoid}, Cint), svg.node.ptr, layout.doc.ptr, 1)
        ptr == C_NULL && error("Could not copy the rendered plot into the SVG layout")
        add_child(parent, XMLElement(ptr))
    finally
        free(rendered)
    end
    return layout
end

"""Write the current layout document to an SVG file."""
write_svg(layout::FigureLayout, filename::AbstractString) = _write_svg(layout.doc, filename)

function _write_svg(doc::XMLDocument, filename::AbstractString)
    # LightXML.save_file enables pretty-printing. In SVG text, indentation
    # inserted around tspan children can become visible spaces in Inkscape.
    bytes = GC.@preserve doc ccall((:xmlSaveFileEnc, LightXML.libxml2), Cint,
                                   (Cstring, Ptr{Cvoid}, Cstring), filename, doc.ptr, "UTF-8")
    bytes < 0 && throw(LightXML.XMLWriteError("Failed to save XML to file $filename"))
    return Int(bytes)
end

# Some converters derive their viewport from the visible ink when the SVG
# omits a dimension. Supply the resolved page on the conversion copy only.
function _write_conversion_svg(layout, filename)
    svg = root(layout.doc)
    if has_attribute(svg, "width") && has_attribute(svg, "height")
        return write_svg(layout, filename)
    end
    ptr = GC.@preserve layout ccall((:xmlCopyDoc, LightXML.libxml2), LightXML.Xptr,
                                    (Ptr{Cvoid}, Cint), layout.doc.ptr, 1)
    ptr == C_NULL && error("Could not copy the SVG layout for export")
    doc = XMLDocument(ptr)
    try
        set_attributes(root(doc); width="$(layout.svg_width_mm)mm", height="$(layout.svg_height_mm)mm")
        _write_svg(doc, filename)
    finally
        free(doc)
    end
end

"""
    save(layout, filename; hide_layers=layout.hidden_layers, dpi=nothing)

Hide the requested layers and write the composed SVG. PDF and PNG export
use `rsvg-convert` or `inkscape` on the system PATH. PNG dimensions are
rounded to the nearest pixel at `dpi` (default 96), and the file records
that print resolution.
"""
function save(layout::FigureLayout, filename::AbstractString;
              hide_layers=layout.hidden_layers, dpi::Union{Nothing,Real}=nothing)
    format = lowercase(splitext(filename)[2])
    format in (".svg", ".pdf", ".png") || throw(ArgumentError(
        "Unsupported output format '$format'. Use .svg, .pdf or .png."))
    if !isnothing(dpi) && format != ".svg"
        format == ".png" || throw(ArgumentError("dpi is supported only for PNG output"))
        isfinite(dpi) && dpi > 0 || throw(ArgumentError("dpi must be positive and finite"))
    end
    for name in hide_layers
        hide_layer!(layout, name)
    end
    if format == ".svg"
        write_svg(layout, filename)
    else
        mktempdir(dirname(abspath(filename))) do dir
            svg = joinpath(dir, "layout.svg")
            output = joinpath(dir, "page" * format)
            _write_conversion_svg(layout, svg)
            _convert_svg(layout, svg, output, format, something(dpi, 96))
            Base.Filesystem.rename(output, filename)
        end
    end
    return filename
end

function _convert_svg(layout, svg, destination, format, dpi)
    rsvg = Sys.which("rsvg-convert")
    inkscape = Sys.which("inkscape")
    isnothing(rsvg) && isnothing(inkscape) &&
        error("Install rsvg-convert or Inkscape on PATH to export $format files")

    if format == ".pdf"
        if isnothing(rsvg)
            _inkscape_pdf(inkscape, svg, destination, layout)
        else
            width, height = "$(layout.svg_width_mm)mm", "$(layout.svg_height_mm)mm"
            run(`$rsvg -f pdf --page-width $width --page-height $height -o $destination $svg`)
        end
    else
        width, height = map((layout.svg_width_mm, layout.svg_height_mm)) do mm
            max(1, round(Int, mm * dpi / 25.4))
        end
        raster = joinpath(dirname(destination), "rendered.png")
        if isnothing(rsvg)
            run(`$inkscape --export-area-page --export-width=$width --export-height=$height
                 --export-type=png --export-filename=$raster $svg`)
        else
            # Interpret CSS lengths at 96 px/in; scale only the final raster.
            run(`$rsvg -f png -d 96 -p 96 -w $width -h $height -o $raster $svg`)
        end
        _write_png_with_dpi(raster, destination, dpi)
    end
end
