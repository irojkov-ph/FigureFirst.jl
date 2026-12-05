"""
    FigureSlot

A guide rectangle in the template. Its `x`, `y`, `width`, and `height`
are SVG user units local to the rectangle. The affine matrix `transform` maps
these coordinates into the document's viewBox.
"""
struct FigureSlot
    x::Float64
    y::Float64
    width::Float64
    height::Float64
    transform::Matrix{Float64}
end

const SlotKey = Union{String,Tuple{String,String}}

struct PlotTarget
    slot::FigureSlot
    fit::Symbol
end

"""
    FigureLayout(filename; hide_layers=String[], dpi=300)

Read an Inkscape SVG with FigureFirst annotations. Each annotated rectangle
can guide the placement of a whole plot or its data area.
Use `keys(layout.slots)` to list the rectangle names. A rectangle inside a
legacy FigureFirst figure group has the key `(figure_name, rectangle_name)`.
`dpi` determines the pixel dimensions of plots fitted to these rectangles.
`save` hides the named layers when writing the composed document.
"""
struct FigureLayout
    filename::String
    doc::XMLDocument
    viewbox::Vector{Float64}
    svg_width_mm::Float64
    svg_height_mm::Float64
    mm_per_unit::Tuple{Float64,Float64}
    slots::Dict{SlotKey,FigureSlot}
    plot_targets::WeakKeyDict{Plots.Plot,PlotTarget}
    hidden_layers::Vector{String}
    dpi::Float64
end
