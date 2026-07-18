# types.jl — Core data structures for FigureFirst.jl

"""
    AffineTransform

A 2D affine transform represented as a 3×3 matrix acting on homogeneous
column vectors [x, y, 1]'.
"""
const AffineTransform = Matrix{Float64}  # 3×3

identity_transform() = Float64[1 0 0; 0 1 0; 0 0 1]

"""
    FFAxis

Represents one matplotlib axes placeholder parsed from an SVG rect element.

Fields:
- `name`:     the `figurefirst:name` attribute
- `fig_name`: name of the parent `figurefirst:figure`
- `x`, `y`:   top-left corner in SVG user coordinates (after all transforms)
- `width`, `height`: dimensions in SVG user coordinates (after all transforms)
- `axis`:     the PyPlot Axes object (populated by `make_figures!`)
- `attrs`:    any extra key-value attributes from the SVG element
"""
mutable struct FFAxis
    name::String
    fig_name::String
    x::Float64
    y::Float64
    width::Float64
    height::Float64
    axis::Any           # PyPlot Axes object or nothing
    attrs::Dict{String,String}
end

FFAxis(name, fig_name, x, y, w, h) =
    FFAxis(name, fig_name, x, y, w, h, nothing, Dict{String,String}())


"""
    FFFigure

Represents one matplotlib Figure, grouping several `FFAxis` objects.

Fields:
- `name`:   the `figurefirst:name` attribute
- `axes`:   ordered list of `FFAxis` belonging to this figure
- `figure`: the PyPlot Figure object (populated by `make_figures!`)
"""
mutable struct FFFigure
    name::String
    axes::Vector{FFAxis}
    figure::Any         # PyPlot Figure object or nothing
end

FFFigure(name) = FFFigure(name, FFAxis[], nothing)


"""
    FigureLayout

Top-level object holding the parsed SVG document and all figure/axis objects.

Fields:
- `filename`:     path to the source SVG file
- `doc`:          parsed LightXML document
- `viewbox`:      `[x, y, w, h]` from the SVG `viewBox` attribute
- `svg_width_mm`: physical width in mm (from `width` attribute)
- `svg_height_mm`:physical height in mm (from `height` attribute)
- `axes`:         `Dict{Tuple{String,String}, FFAxis}` keyed by `(fig_name, axis_name)`
- `figures`:      `Dict{String, FFFigure}`
- `hidden_layers`:layer names that will be hidden on `save`
- `dpi`:          resolution used when creating matplotlib figures
"""
mutable struct FigureLayout
    filename::String
    doc::Any                                    # LightXML XMLDocument
    viewbox::Vector{Float64}                    # [vx, vy, vw, vh]
    svg_width_mm::Float64
    svg_height_mm::Float64
    axes::Dict{Tuple{String,String}, FFAxis}
    figures::Dict{String, FFFigure}
    hidden_layers::Vector{String}
    dpi::Int
end
