"""
    FigureFirst

Julia analogue of the Python `figurefirst` package.

FigureFirst lets you design multi-panel figure layouts in Inkscape (as SVG
files), then use those layouts to create properly positioned matplotlib
figures via PyPlot.jl.  The rendered plot is inserted back into the SVG so
the final document contains both the vector artwork and the data plots.

# Typical workflow
```julia
using FigureFirst
using PyPlot

# 1. Load an SVG layout created in Inkscape
layout = FigureLayout("my_layout.svg", make_figures=true, hide_layers=["Layout"])

# 2. Plot into the axes defined in the SVG
ax = layout.axes[("fig", "a")].axis
ax.plot(1:10, rand(10), color="black", linewidth=1.5)
ax.set_xlabel("x")
adjust_spines!(ax)

# 3. Save the result back into the SVG (and optionally as PDF)
clear_fflayer!(layout, "mpl_layer")
append_figure_to_layer!(layout, gcf(), "mpl_layer")
save(layout, "output.svg")
save(layout, "output.pdf")
```
"""
module FigureFirst

using LightXML
using PyPlot

# Core types
include("types.jl")

# SVG loading and parsing
include("svg_parsing.jl")

# Layout / figure creation
include("layout.jl")

# Output helpers
include("output.jl")

# Matplotlib formatting helpers
include("helpers.jl")

# matplotlib ↔ FigureFirst SVG conversion
include("conversion.jl")

# ---------------------------------------------------------------------------
# Public exports
# ---------------------------------------------------------------------------

export FigureLayout,
       FFFigure,
       FFAxis,
       # Figure creation
       make_figures!,
       # Output
       clear_fflayer!,
       append_figure_to_layer!,
       write_svg,
       save,
       to_svg_buffer,
       # Layer helpers
       hide_layer!,
       show_layer!,
       # Formatting helpers
       adjust_spines!,
       kill_spines!,
       kill_labels!,
       set_fontsize!,
       fix_mpl_svg!,
       # Conversion
       mpl_fig_to_figurefirst_svg,
       add_mpl_fig_to_figurefirst_svg

end # module FigureFirst