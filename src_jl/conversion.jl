# conversion.jl — Convert matplotlib figures to FigureFirst-annotated SVG templates

using LightXML
using PyPlot

const FF_NS_URI = "http://flyranch.github.io/figurefirst/"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

"""
    _get_empty_svg_document(width_mm, height_mm) -> XMLDocument

Create a minimal SVG document with the correct namespaces and a viewBox
equal to the physical dimensions in mm.
"""
function _get_empty_svg_document(width_mm::Float64, height_mm::Float64)
    doc  = XMLDocument()
    root = create_root(doc, "svg")
    set_attribute(root, "xmlns",            "http://www.w3.org/2000/svg")
    set_attribute(root, "xmlns:inkscape",   "http://www.inkscape.org/namespaces/inkscape")
    set_attribute(root, "xmlns:sodipodi",   "http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd")
    set_attribute(root, "xmlns:figurefirst", FF_NS_URI)
    set_attribute(root, "width",   "$(width_mm)mm")
    set_attribute(root, "height",  "$(height_mm)mm")
    set_attribute(root, "viewBox", "0 0 $width_mm $height_mm")
    set_attribute(root, "version", "1.1")
    return doc
end

"""
    _axes_pos_to_mm(ax, fig_w_in, fig_h_in)
        -> (x_mm, y_mm, w_mm, h_mm)

Convert a matplotlib axes position (in figure-normalized [0,1] coords) to
millimetres in the SVG coordinate system (origin at top-left).

- `ax`:       matplotlib Axes object
- `fig_w_in`: figure width in inches
- `fig_h_in`: figure height in inches
"""
function _axes_pos_to_mm(ax, fig_w_in::Float64, fig_h_in::Float64)
    mm_per_in = 25.4
    pos = ax.get_position()   # Bbox with x0,y0,x1,y1 in [0,1]
    left   = pos.x0
    bottom = pos.y0
    width  = pos.x1 - pos.x0
    height = pos.y1 - pos.y0

    x_mm = left   * fig_w_in * mm_per_in
    w_mm = width  * fig_w_in * mm_per_in
    h_mm = height * fig_h_in * mm_per_in
    # SVG y origin is top-left; matplotlib y origin is bottom-left
    y_mm = (1.0 - bottom - height) * fig_h_in * mm_per_in

    return x_mm, y_mm, w_mm, h_mm
end

"""
    _create_rect_for_ax!(parent_el, ax, axis_name, fig_w_in, fig_h_in)

Create a `<rect>` element with a `<figurefirst:axis>` child inside
`parent_el`, positioned to match `ax`.
"""
function _create_rect_for_ax!(parent_el::XMLElement, ax,
                               axis_name::String,
                               fig_w_in::Float64, fig_h_in::Float64)
    x, y, w, h = _axes_pos_to_mm(ax, fig_w_in, fig_h_in)

    rect = new_child(parent_el, "rect")
    set_attribute(rect, "x",      string(x))
    set_attribute(rect, "y",      string(y))
    set_attribute(rect, "width",  string(w))
    set_attribute(rect, "height", string(h))
    set_attribute(rect, "style",
        "fill:#000000;fill-opacity:0;stroke:#000000;stroke-width:0.12;stroke-opacity:0.2")

    ff_axis = new_child(rect, "figurefirst:axis")
    set_attribute(ff_axis, "figurefirst:name", axis_name)

    return rect
end


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

"""
    mpl_fig_to_figurefirst_svg(fig, output_filename;
                                figure_name="fig",
                                axis_names=nothing)

Create a new FigureFirst-annotated SVG template from a matplotlib figure.

Each axes in `fig` is annotated with a `<figurefirst:axis>` element inside a
`<rect>` that matches its position.  The result can be opened in Inkscape as
a layout template.

# Arguments
- `fig`:             a PyPlot Figure object
- `output_filename`: path for the output SVG file
- `figure_name`:     `figurefirst:name` for the figure container
- `axis_names`:      optional `Vector{String}` with a name for each axes
                     (in the same order as `fig.get_axes()`); defaults to
                     `["ax1", "ax2", ...]`

# Returns the output filename.
"""
function mpl_fig_to_figurefirst_svg(fig, output_filename::String;
                                    figure_name::String = "fig",
                                    axis_names = nothing)
    mm_per_in  = 25.4
    figsize    = fig.get_size_inches()  # [w_in, h_in]
    fig_w_in   = Float64(figsize[1])
    fig_h_in   = Float64(figsize[2])
    width_mm   = fig_w_in  * mm_per_in
    height_mm  = fig_h_in  * mm_per_in

    doc  = _get_empty_svg_document(width_mm, height_mm)
    r    = LightXML.root(doc)

    # Create a single Inkscape layer that holds the layout
    layer = new_child(r, "g")
    set_attribute(layer, "inkscape:groupmode", "layer")
    set_attribute(layer, "inkscape:label",     "Layout")
    set_attribute(layer, "id",                 "layout_layer")

    # Add figurefirst:figure annotation
    ff_fig = new_child(layer, "figurefirst:figure")
    set_attribute(ff_fig, "figurefirst:name", figure_name)

    axes_list = collect(fig.get_axes())
    names = axis_names !== nothing ? axis_names :
            ["ax$(i)" for i in 1:length(axes_list)]

    length(names) == length(axes_list) ||
        error("axis_names length ($(length(names))) must match " *
              "number of axes ($(length(axes_list)))")

    for (ax, aname) in zip(axes_list, names)
        _create_rect_for_ax!(layer, ax, aname, fig_w_in, fig_h_in)
    end

    # Add a blank target layer for matplotlib output
    target_layer = new_child(root, "g")
    set_attribute(target_layer, "inkscape:groupmode", "layer")
    set_attribute(target_layer, "inkscape:label",     "mpl_layer")
    set_attribute(target_layer, "id",                 "mpl_layer")
    ff_target = new_child(target_layer, "figurefirst:targetlayer")
    set_attribute(ff_target, "figurefirst:name", "mpl_layer")

    save_file(doc, output_filename)
    free(doc)
    return output_filename
end


"""
    add_mpl_fig_to_figurefirst_svg(existing_svg, fig, output_filename;
                                   figure_name="fig",
                                   layer_name="Layout",
                                   axis_names=nothing)

Inject `figurefirst:axis` annotations derived from `fig` into an existing
SVG file, writing the result to `output_filename`.

Useful for adding a layout template layer to an SVG that was not originally
created with FigureFirst.
"""
function add_mpl_fig_to_figurefirst_svg(existing_svg::String, fig,
                                        output_filename::String;
                                        figure_name::String = "fig",
                                        layer_name::String  = "Layout",
                                        axis_names = nothing)
    doc  = parse_file(existing_svg)
    r    = LightXML.root(doc)

    mm_per_in = 25.4
    figsize   = fig.get_size_inches()
    fig_w_in  = Float64(figsize[1])
    fig_h_in  = Float64(figsize[2])

    # Find or create the target layer
    layer = _find_layer(doc, layer_name)
    if layer === nothing
        layer = new_child(r, "g")
        set_attribute(layer, "inkscape:groupmode", "layer")
        set_attribute(layer, "inkscape:label",     layer_name)
        set_attribute(layer, "id",                 replace(layer_name, " " => "_"))
    end

    # Add figurefirst:figure if not already present
    has_fig = any(LightXML.name(c) == "figurefirst:figure"
                  for c in child_elements(layer))
    if !has_fig
        ff_fig = new_child(layer, "figurefirst:figure")
        set_attribute(ff_fig, "figurefirst:name", figure_name)
    end

    axes_list = collect(fig.get_axes())
    names = axis_names !== nothing ? axis_names :
            ["ax$(i)" for i in 1:length(axes_list)]

    for (ax, aname) in zip(axes_list, names)
        _create_rect_for_ax!(layer, ax, aname, fig_w_in, fig_h_in)
    end

    save_file(doc, output_filename)
    free(doc)
    return output_filename
end
