# FigureFirst.jl

Design a figure layout in Inkscape, then fill its panels with Plots.jl. By default, each guide rectangle sets the position and size of the area where the data is drawn. You can align the axes across panels and keep illustrations, panel letters, and other artwork in the SVG.

FigureFirst.jl is inspired by the Python package **FigureFirst**. The Python workflow turns annotated rectangles into Matplotlib axes and lets you draw on those axes. In Julia, you create an ordinary Plots.jl plot, size it to a named rectangle, and append it to an Inkscape layer. The embedded plot has a transparent background and can be selected and moved as a group. [Original FigureFirst project](https://github.com/FlyRanch/figurefirst)

![Six Plots.jl panels composed with the original Inkscape artwork](example/output/figure.png)

## Installation

In the Julia environment where you make your plots, install FigureFirst.jl from GitHub and add Plots.jl. This package supports Julia 1.9 and later 1.x releases.

```julia
using Pkg
Pkg.add(url="https://github.com/irojkov-ph/FigureFirst.jl.git")
Pkg.add("Plots")
```

SVG export works with the Julia dependencies alone. For PDF and PNG export, install `rsvg-convert` or `inkscape` on your `PATH`.

## Run the example

From the repository root, instantiate the Julia environment and run the example.

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. example/compose_figure.jl
```

The example fills six rectangles and writes SVG, PDF, and PNG files to `example/output/`. Panels `a` through `d` use their guides for the data area. Panel `e` and its inset `f` use `fit=:figure` because their guides include room for labels and margins. [Example script](example/compose_figure.jl) · [Inkscape template](example/layout.svg) · [Composed SVG](example/output/figure.svg) · [Composed PDF](example/output/figure.pdf)

## Place a plot

Start Julia with `julia --project=.` from the repository root. This example fills panel `b` and hides the guide rectangles when saving.

```julia
using FigureFirst, Plots

layout = FigureLayout("example/layout.svg"; hide_layers=["Guides"], dpi=300)
x = range(0, 2π; length=200)
p = plot(x, sin.(x); xlabel="Phase (rad)", ylabel="Signal",
         legend=false, bottom_margin=4Plots.mm)

set_size_according_layout!(p, layout, "b")
append_figure_to_layer!(layout, p, "Plots")
save(layout, "my_figure.svg")
```

Sizing records which rectangle belongs to each plot. You can size several plots first and append them in whichever order they should be drawn.

### Choose what the guide rectangle fits

`set_size_according_layout!` defaults to `fit=:plotarea`. This mode supports a single 2D Cartesian plot using the GR backend. A 60 mm × 40 mm guide gives the data area those dimensions in the exported SVG. Leave room around the guide for tick labels, axis labels, titles, outside legends, and colorbars. Panels with the same guide width will have the same plotting width even if their tick labels take up different amounts of space. If you fix both the axis limits and the data aspect ratio, choose a guide with a matching aspect ratio.

Use `fit=:figure` when the guide reserves space for the entire canvas, including its labels, legend, and margins. Choose this mode for figures with multiple subplots, 3D or polar plots, and other SVG-capable backends. If an existing template was designed for whole figures, add the keyword to its sizing calls to preserve the original placement.

```julia
set_size_according_layout!(p, layout, "a"; fit=:figure)
```

## Prepare an Inkscape template

1. Create a guide layer and draw a rectangle for each whole figure or data area you want to place. Put panel letters and artwork you want to keep visible on a separate layer.
2. In Inkscape’s XML Editor, give the SVG root the namespace declaration `xmlns:figurefirst="http://flyranch.github.io/figurefirst/"`. Add a `figurefirst:axis` child to each guide rectangle and give it a unique `figurefirst:name`. Panel `a` looks like this in the SVG.

   ```xml
   <rect x="10" y="15" width="80" height="50">
     <figurefirst:axis figurefirst:name="a"/>
   </rect>
   ```

3. Create an output layer, such as `Plots`, in the Layers and Objects panel. Its displayed name is the `inkscape:label` used by Julia. Pass the guide layer’s name in `hide_layers` if you want to hide it in the export.

Use `keys(layout.slots)` to inspect the available rectangle identifiers. A bare name such as `"a"` selects a unique rectangle. Existing templates with `figurefirst:figure` groups can still use `(figure_name, rectangle_name)` to distinguish rectangles with the same name. The conventional `("fig", "a")` spelling also works for an ungrouped rectangle named `"a"`.

## Choose the output layer

- `append_figure_to_layer!(layout, p)` appends to the topmost outer Inkscape layer in stacking order. In the example template this is `Plots`.
- `append_figure_to_layer!(layout, p, "Plots")` selects an existing layer by its label. If no label matches, a unique legacy `figurefirst:targetlayer` name also works. A missing or ambiguous destination raises an error.
- `clear_fflayer!(layout, "Plots")` clears the artwork from that layer. Use it before appending if you are rebuilding plots in a previously exported SVG.

## Export and test

Choose the output format with the filename extension.

```julia
save(layout, "figure.svg")
save(layout, "figure.pdf")
save(layout, "figure.png"; dpi=300)
```

The PDF uses the SVG’s physical page size. The PNG records its print resolution and rounds each page dimension to the nearest pixel. Its default resolution is 96 DPI. The `dpi` passed to `FigureLayout` controls the pixel size of embedded plots, independently of the final PNG resolution.

Run the package tests with `julia --project=. -e 'using Pkg; Pkg.test()'`.

## License

FigureFirst.jl is distributed under the MIT license. The original Python FigureFirst project's MIT notice is included with the package. [License](LICENSE) · [Upstream notice](THIRD_PARTY_NOTICES.txt)
