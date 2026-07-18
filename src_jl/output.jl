# output.jl — SVG output, layer management, save, and PDF export

using LightXML

# ---------------------------------------------------------------------------
# Render a matplotlib figure to an SVG string
# ---------------------------------------------------------------------------

"""
    to_svg_buffer(fig) -> String

Render a PyPlot figure to an in-memory SVG string.
"""
function to_svg_buffer(fig)::String
    path = tempname() * ".svg"
    fig.savefig(path, format="svg", bbox_inches="tight")
    svg_str = read(path, String)
    rm(path, force=true)
    return svg_str
end


# ---------------------------------------------------------------------------
# Layer helpers
# ---------------------------------------------------------------------------

"""
    _get_or_create_layer!(layout, layer_name) -> XMLElement

Return the Inkscape layer `<g>` with `inkscape:label == layer_name`,
creating it (appended to the SVG root) if it does not yet exist.
"""
function _get_or_create_layer!(layout::FigureLayout, layer_name::String)
    layer = _find_layer(layout.doc, layer_name)
    if layer === nothing
        r = LightXML.root(layout.doc)
        layer = new_child(r, "g")
        set_attribute(layer, "inkscape:groupmode", "layer")
        set_attribute(layer, "inkscape:label", layer_name)
        set_attribute(layer, "id", "fifi_layer_" * replace(layer_name, " " => "_"))
    end
    return layer
end

"""
    clear_fflayer!(layout, layer_name)

Remove all child elements from the named Inkscape layer.
"""
function clear_fflayer!(layout::FigureLayout, layer_name::String)
    layer = _find_layer(layout.doc, layer_name)
    if layer === nothing
        @warn "clear_fflayer!: layer '$layer_name' not found"
        return
    end
    # Collect then remove all child elements
    children = collect(child_elements(layer))
    for child in children
        unlink(child)
    end
end


# ---------------------------------------------------------------------------
# Append a rendered figure into a layer
# ---------------------------------------------------------------------------

"""
    append_figure_to_layer!(layout, fig, layer_name)

Render `fig` (a PyPlot Figure) to SVG and graft its contents into the named
layer of `layout.doc`.

The matplotlib SVG is wrapped in a `<g>` group so its coordinates align with
the parent SVG's viewBox: the figure is assumed to span the full layout
dimensions.
"""
function append_figure_to_layer!(layout::FigureLayout, fig, layer_name::String)
    svg_str = to_svg_buffer(fig)

    # Parse the rendered SVG
    mpl_doc = parse_string(svg_str)
    mpl_root = LightXML.root(mpl_doc)

    # Matplotlib emits <use xlink:href="…"> elements.  The layout SVG may
    # not already declare this namespace, so make the merged document valid.
    layout_root = LightXML.root(layout.doc)
    if attribute(layout_root, "xmlns:xlink") === nothing
        set_attribute(layout_root, "xmlns:xlink", "http://www.w3.org/1999/xlink")
    end

    # Get the target layer (create if needed)
    layer = _get_or_create_layer!(layout, layer_name)

    # Wrap contents in a <g> that carries the same viewBox transform so that
    # the rendered figure sits correctly inside the layout coordinate space.
    # matplotlib's SVG uses its own coordinate system; we scale it to match.
    mpl_vb_str = attribute(mpl_root, "viewBox")
    layout_vw  = layout.viewbox[3]
    layout_vh  = layout.viewbox[4]
    mpl_w_str  = attribute(mpl_root, "width")
    mpl_h_str  = attribute(mpl_root, "height")

    # Determine scale from matplotlib figure pts/px → layout user units (mm)
    # matplotlib reports width/height in "pt" by default in its SVG output.
    # We derive the scale so the figure spans the full layout.
    sx = layout_vw
    sy = layout_vh
    if mpl_vb_str !== nothing
        mpl_vb = parse_viewbox(mpl_vb_str)
        sx = layout_vw / mpl_vb[3]
        sy = layout_vh / mpl_vb[4]
    end

    wrapper = new_child(layer, "g")
    set_attribute(wrapper, "id", "fifi_mpl_" * layer_name * "_" * string(round(Int, time() * 1000) % 1_000_000))
    set_attribute(wrapper, "transform", "scale($sx,$sy)")

    # Graft all child elements of the matplotlib SVG root into the wrapper
    for child in collect(child_elements(mpl_root))
        tag = LightXML.name(child)
        # Skip metadata/defs that would conflict; copy the main <g> content
        if tag in ("metadata", "sodipodi:namedview")
            continue
        end
        # re-parent directly
        add_child(wrapper, child)
    end

    return layout
end


# ---------------------------------------------------------------------------
# Write SVG to disk
# ---------------------------------------------------------------------------

"""
    write_svg(layout, filename)

Serialize the (possibly modified) `layout.doc` XML document to `filename`.
"""
function write_svg(layout::FigureLayout, filename::String)
    save_file(layout.doc, filename)
end


# ---------------------------------------------------------------------------
# Save in an extension-selected output format
# ---------------------------------------------------------------------------

"""
    save(layout, filename; hide_layers=layout.hidden_layers, dpi=nothing)

Hide the requested Inkscape layers, then save the composed FigureFirst layout
in the format selected by `filename`'s extension. Supported formats are:
- `.svg`: vector SVG document
- `.pdf`: PDF converted from a temporary SVG
- `.png`: PNG converted from a temporary SVG

For PNG output, `dpi` controls the rasterization resolution. If it is not
provided, the SVG converter's default resolution is used.

Does **not** re-show layers afterwards; create a fresh `FigureLayout` for the
next iteration if you need them visible again.

PDF and PNG conversion requires either `rsvg-convert` (from librsvg) or
`inkscape` on `PATH`.
"""
function save(layout::FigureLayout, filename::String;
              hide_layers::Vector{String} = layout.hidden_layers,
              dpi::Union{Nothing,Real} = nothing)
    for lname in hide_layers
        hide_layer!(layout, lname)
    end

    extension = lowercase(last(splitext(filename)))
    if extension == ".svg"
        write_svg(layout, filename)
    elseif extension in (".pdf", ".png")
        dpi !== nothing && dpi <= 0 && error("dpi must be positive")
        svg_filename = tempname() * ".svg"
        try
            write_svg(layout, svg_filename)
            _convert_svg(svg_filename, filename, extension[2:end]; dpi=dpi)
        finally
            rm(svg_filename, force=true)
        end
    else
        error("Unsupported FigureFirst output format '$extension'. " *
              "Supported formats are .svg, .pdf, and .png.")
    end
    return filename
end


# ---------------------------------------------------------------------------
# SVG conversion via external tool
# ---------------------------------------------------------------------------

"""
    _convert_svg(svg_filename, output_filename, format; tool=:auto, dpi=nothing)

Convert an SVG file to `format` using an external command-line tool.

`format` must be `"pdf"` or `"png"`. `rsvg-convert` is preferred, with
Inkscape used as a fallback. `dpi` is applied only for PNG output.
"""
function _convert_svg(svg_filename::String, output_filename::String,
                      format::String; tool::Symbol = :auto,
                      dpi::Union{Nothing,Real} = nothing)
    format in ("pdf", "png") || error("Unsupported conversion format: $format")
    dpi === nothing || format == "png" ||
        error("dpi is supported only when saving PNG output")

    if dpi === nothing
        rsvg_cmd = `rsvg-convert -f $format -o $output_filename $svg_filename`
        ink_cmd = `inkscape --export-type=$format --export-filename=$output_filename $svg_filename`
    else
        rsvg_cmd = `rsvg-convert -f png -d $dpi -p $dpi -o $output_filename $svg_filename`
        ink_cmd = `inkscape --export-type=png --export-dpi=$dpi --export-filename=$output_filename $svg_filename`
    end

    if tool == :rsvg
        run(rsvg_cmd)
    elseif tool == :inkscape
        run(ink_cmd)
    else  # :auto
        if !isnothing(Sys.which("rsvg-convert"))
            run(rsvg_cmd)
        elseif !isnothing(Sys.which("inkscape"))
            run(ink_cmd)
        else
            error("save: neither `rsvg-convert` nor `inkscape` found on PATH; " *
                  "one is required for .$format output.")
        end
    end
    return output_filename
end
