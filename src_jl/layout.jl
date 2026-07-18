# layout.jl — FigureLayout constructor, coordinate transforms, figure creation

using PyPlot

# ---------------------------------------------------------------------------
# Coordinate transforms
# ---------------------------------------------------------------------------

"""
    _vb_to_norm(layout, x, y, w, h) -> (left, bottom, width, height)

Convert an SVG-coordinate bounding box (x, y top-left, w, h) into matplotlib
normalized coordinates [0, 1] × [0, 1].

SVG origin is top-left; matplotlib origin is bottom-left, so y is flipped.
The `viewBox` of the SVG defines the user coordinate extent.
"""
function _vb_to_norm(layout::FigureLayout,
                     x::Float64, y::Float64,
                     w::Float64, h::Float64)
    vx, vy, vw, vh = layout.viewbox
    left   = (x - vx) / vw
    # matplotlib bottom = distance from the bottom edge = total - (top-left y + height)
    bottom = 1.0 - ((y - vy) + h) / vh
    width  = w / vw
    height = h / vh
    return left, bottom, width, height
end


# ---------------------------------------------------------------------------
# FigureLayout constructor
# ---------------------------------------------------------------------------

"""
    FigureLayout(filename; make_figures=false, hide_layers=String[], dpi=300)

Load a FigureFirst-annotated SVG file and parse it into a `FigureLayout`.

# Arguments
                   hidden when `save` is called

# Example
```julia
layout = FigureLayout("my_layout.svg", make_figures=true, hide_layers=["Layer 3"])
ax = layout.axes[("fig", "a")].axis
ax.plot(1:10, rand(10))
```
"""
function FigureLayout(filename::String;
                      make_figures::Bool = false,
                      hide_layers::Vector{String} = String[],
                      dpi::Int = 300)
    doc, viewbox, svg_w, svg_h = load_svg(filename)

    layout = FigureLayout(
        filename,
        doc,
        viewbox,
        svg_w,
        svg_h,
        Dict{Tuple{String,String}, FFAxis}(),
        Dict{String, FFFigure}(),
        hide_layers,
        dpi,
    )

    parse_layout!(layout)

    if make_figures
        make_figures!(layout)
    end

    return layout
end


# ---------------------------------------------------------------------------
# Figure / axes creation
# ---------------------------------------------------------------------------

"""
    make_figures!(layout::FigureLayout)

Create a PyPlot `Figure` for each `FFFigure` and add a properly positioned
`Axes` for each `FFAxis`.  The axes positions are derived by converting the
SVG bounding boxes to matplotlib normalized coordinates.

After this call, `layout.axes[(fig_name, axis_name)].axis` holds the
corresponding `PyPlot.PyObject` axes instance.
"""
function make_figures!(layout::FigureLayout)
    vx, vy, vw, vh = layout.viewbox
    # Physical size of the full SVG in inches (for the figure size)
    mm_per_in = 25.4
    fig_w_in = layout.svg_width_mm / mm_per_in
    fig_h_in = layout.svg_height_mm / mm_per_in

    for (fig_name, fff) in layout.figures
        # Create a matplotlib Figure with the same physical dimensions
        fig = plt.figure(figsize=(fig_w_in, fig_h_in), dpi=layout.dpi)
        fff.figure = fig

        for ffax in fff.axes
            left, bottom, width, height =
                _vb_to_norm(layout, ffax.x, ffax.y, ffax.width, ffax.height)
            ax = fig.add_axes([left, bottom, width, height])
            ffax.axis = ax
        end
    end
end


# ---------------------------------------------------------------------------
# Layer visibility helpers (used by output.jl and save)
# ---------------------------------------------------------------------------

"""
    _find_layer(doc, layer_name) -> XMLElement or nothing

Find an Inkscape layer `<g>` element by its `inkscape:label` attribute.
"""
function _find_layer(doc, layer_name::String)
    r = LightXML.root(doc)
    _find_layer_in(r, layer_name)
end

function _find_layer_in(el::XMLElement, layer_name::String)
    for child in child_elements(el)
        lbl = inkscape_attr(child, "label")
        if lbl == layer_name
            return child
        end
        # In a FigureFirst template, the output layer is often identified by
        # a nested <figurefirst:targetlayer figurefirst:name="…"/> rather
        # than by its Inkscape display label.
        if LightXML.name(child) == "g"
            for grandchild in child_elements(child)
                if (LightXML.name(grandchild) == "targetlayer" ||
                    LightXML.name(grandchild) == "figurefirst:targetlayer") &&
                   ff_attr(grandchild, "name") == layer_name
                    return child
                end
            end
        end
        result = _find_layer_in(child, layer_name)
        result !== nothing && return result
    end
    return nothing
end

"""
    hide_layer!(layout, layer_name)

Set `display:none` on the named Inkscape layer.
"""
function hide_layer!(layout::FigureLayout, layer_name::String)
    layer = _find_layer(layout.doc, layer_name)
    layer === nothing && @warn "Layer not found: $layer_name"
    if layer !== nothing
        style = attribute(layer, "style")
        if style === nothing || style == ""
            set_attribute(layer, "style", "display:none")
        elseif !occursin("display", style)
            set_attribute(layer, "style", style * ";display:none")
        else
            # Replace existing display value
            new_style = replace(style, r"display\s*:\s*[^;]+" => "display:none")
            set_attribute(layer, "style", new_style)
        end
    end
end

"""
    show_layer!(layout, layer_name)

Remove the `display:none` style from the named Inkscape layer.
"""
function show_layer!(layout::FigureLayout, layer_name::String)
    layer = _find_layer(layout.doc, layer_name)
    layer === nothing && @warn "Layer not found: $layer_name"
    if layer !== nothing
        style = attribute(layer, "style")
        if style !== nothing
            new_style = replace(style, r";\s*display\s*:\s*[^;]+" => "")
            new_style = replace(new_style, r"display\s*:\s*[^;]+" => "")
            set_attribute(layer, "style", strip(new_style, [';', ' ']))
        end
    end
end
