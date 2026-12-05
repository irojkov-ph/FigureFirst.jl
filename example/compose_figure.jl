using FigureFirst
using Plots


# ---------------------------------------------------------------------------
# 1. Load the SVG layout
# ---------------------------------------------------------------------------
layout = FigureLayout(
    joinpath(@__DIR__, "layout.svg");
    hide_layers  = ["Guides"],
    dpi          = 300,
)


# ---------------------------------------------------------------------------
# 2. Create a plot as you usually would with Plots.jl
# ---------------------------------------------------------------------------
weights = [1.0, 0.50, 0.22, 0.10]
packet(x) = exp(-x^2) * sum(w * cospi(k * x) for (k, w) in pairs(weights)) / sum(weights)

x = range(-2, 2; length=201)
y = packet.(x)

plot_a = plot(x, y; xlabel="Offset from center", ylabel="u", yticks=[0, 0.5, 1], lw=2,
              bottom_margin=7Plots.mm, left_margin=2Plots.mm, xlims=(-2, 2), box=:on,
              legend=false, grid=false, tickfontsize=16, guidefontsize=16, c="#25668B")


# ---------------------------------------------------------------------------
# 3. Set the plot size according to layout and append the plot to the layout
# ---------------------------------------------------------------------------
set_size_according_layout!(plot_a, layout, "a")
# The layout now remembers that this plot belongs in rectangle "a".
append_figure_to_layer!(layout, plot_a, "Plots")


# ---------------------------------------------------------------------------
# 4. This kind of pipeline allows you to create multiple plots and
#    append them to the layout systematically
# ---------------------------------------------------------------------------
# Create reusable style for plots
blue, orange = "#25668B", "#C45433"
style = (legend=false, grid=false, box=:on,
         tickfontsize=16, guidefontsize=16, titlefontsize=16,
         bottom_margin=3Plots.mm)

# Create plot (b)
plot_b = bar(eachindex(weights), weights; style..., xlabel="Mode", ylabel="Weight",
             xticks=eachindex(weights), color=orange, linecolor=orange, bar_width=0.65)

# Create plot (c)
slope = diff(y) ./ step(x)
samples = 1:3:length(slope)
plot_c = plot(y[1:end-1], slope; style..., xlabel="u", ylabel="du/dx",
             color=blue, linealpha=0.45)
scatter!(plot_c, y[samples], slope[samples]; color=blue, markersize=3.5, markerstrokewidth=0.0)

# Create plot (d)
y = range(-2, 2; length=101)
center = -0.65
envelope(y) = exp(-2.5 * (y + center)^2)
field = [packet(xi - center) * envelope(yi) for yi in y, xi in x]
colors = cgrad([blue, "#F8F6EF", orange])
plot_d = heatmap(x, y, field; style..., xlabel="x", ylabel="y", color=colors,
                clims=(-0.35, 0.35), colorbar=false)

# Create plot (e)
plot_e = contour(x, y, field; style..., xlabel="x", ylabel="y", xmirror=true,
                levels=[-0.35:0.05:-0.05;], color=blue, linewidth=2, colorbar=false)
contour!(plot_e, x, y, field; levels=[0.1:0.1:0.8;], color=orange, linewidth=2)
vline!(plot_e, [center]; color=:gray, linestyle=:dash, linewidth=2)

# Rectangle (f) is an inset inside (e)
plot_f = plot(y, envelope.(y); style..., xlabel="y", ylabel="u", title="x = $center",
              color=orange, linewidth=1.6, fillrange=0, fillalpha=0.25)

# Setting size and appending all plots to the layout systematically
fit_style = Dict("b"=>:plotarea,"c"=>:plotarea,"d"=>:plotarea,"e"=>:figure,"f"=>:figure)
for (name, p) in ("b" => plot_b, "c" => plot_c,
                  "d" => plot_d, "e" => plot_e, "f" => plot_f)
    set_size_according_layout!(p, layout, name; fit=fit_style[name])
    append_figure_to_layer!(layout, p, "Plots")
end

# ---------------------------------------------------------------------------
# 5. Saving the figure in either SVG, PDF, or PNG formats
# ---------------------------------------------------------------------------
output = mkpath(joinpath(@__DIR__, "output"))
save(layout, joinpath(output, "figure.svg"))
save(layout, joinpath(output, "figure.pdf"))
save(layout, joinpath(output, "figure.png"); dpi=500)
