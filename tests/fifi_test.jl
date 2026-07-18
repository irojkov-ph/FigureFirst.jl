# fifi_test.jl — Julia analogue of fifi_test.py
# Demonstrates the basic FigureFirst.jl workflow.

if !isdefined(Main, :FigureFirst)
	include("../src_jl/FigureFirst.jl")
	using .FigureFirst
end
using PyPlot

test_dir = @__DIR__

# ---------------------------------------------------------------------------
# 1. Load the SVG layout
# ---------------------------------------------------------------------------
layout = FigureLayout(
    joinpath(test_dir, "test_layout.svg"),
    make_figures = true,
    hide_layers  = ["Layer 3"],
    dpi          = 300,
)

# ---------------------------------------------------------------------------
# 2. Select the axis ("fig", "a") and plot into it
# ---------------------------------------------------------------------------
ffax = layout.axes[("fig", "a")]
ax   = ffax.axis

ax.plot(0:120, 20:140, color="black", linewidth=1.5)
ax.set_xlabel("X-axis label")
ax.set_ylabel("Y-axis label")
ax.set_xticks(0:30:120)
ax.set_yticks(0:5:20)

# ---------------------------------------------------------------------------
# 3. Apply spine formatting
# ---------------------------------------------------------------------------
adjust_spines!(ax, spines=["left", "bottom"])

# ---------------------------------------------------------------------------
# 4. Save the figure back into the SVG
# ---------------------------------------------------------------------------
fig = ffax.axis.get_figure()

clear_fflayer!(layout, "mpl_layer")
append_figure_to_layer!(layout, fig, "mpl_layer")

output_svg = joinpath(test_dir, "test_figure.svg")
save(layout, output_svg)

println("Saved: $output_svg")

# ---------------------------------------------------------------------------
# 5. Optional: export to PDF (requires rsvg-convert or inkscape)
# ---------------------------------------------------------------------------
# output_pdf = joinpath(test_dir, "test_figure.pdf")
# save(layout, output_pdf)

output_png = joinpath(test_dir, "test_figure.png")
save(layout, output_png)