"""
Compose Plots.jl figures with artwork in a FigureFirst-annotated Inkscape SVG.
"""
module FigureFirst

using LightXML
import Ghostscript_jll
import LinearAlgebra
import Plots

export FigureLayout, set_size_according_layout!, append_figure_to_layer!,
       clear_fflayer!, hide_layer!, show_layer!, to_svg_buffer, write_svg, save

include("types.jl")
include("svg_parsing.jl")
include("layout.jl")
include("png.jl")
include("inkscape_pdf.jl")
include("plotarea.jl")
include("output.jl")

end
