# The purple data line connects the two opposite corners of the axis limits.
# Read its rendered endpoints independently of the package's plot-area measurement.
function diagonal_bounds(svg, canvas)
    line = only(n for n in elements(svg) if XML.name(n) == "polyline" &&
                occursin("stroke:#9234ab", something(XML.attribute(n, "style"), "")))
    from, to = map(split(XML.attribute(line, "points"))) do point
        parse.(Float64, split(point, ','))
    end
    vx, vy, vw, vh = FigureFirst.parse_viewbox(XML.attribute(svg, "viewBox"))
    left, top, right, bottom = canvas
    x(u) = left + (u - vx) / vw * (right - left)
    y(v) = top + (v - vy) / vh * (bottom - top)
    return [x(from[1]), y(to[2]), x(to[1]), y(from[2])]
end

@testset "Fit the data area to an Inkscape guide by default" begin
    layout = FigureLayout(TEMPLATE; dpi=300)
    p = plot([0, 1], [0, 1]; linecolor="#9234ab", label="", xlabel="X", ylabel="Value",
             plot_title="Measurements",
             xguidefontcolor="#ee1177", background_color_inside="#667788",
             xlims=(0, 1), ylims=(0, 1), widen=false)
    plot!(p, [0.5, 0.5], [0.3, 0.6]; label="reference", legend=:outerright)
    key = ("overview", "a")
    @test set_size_according_layout!(p, layout, key) === p

    # The mutator also sizes the standalone plot, before any SVG placement.
    doc = XML.parse_string(to_svg_buffer(p))
    try
        w, h = p[:size]
        left, top, right, bottom = diagonal_bounds(XML.root(doc), (0, 0, w, h))
        @test isapprox(right - left, 360; atol=1)
        @test isapprox(bottom - top, 288; atol=1)
    finally
        XML.free(doc)
    end

    # Modifying a margin between sizing and embedding changes the axes' offset.
    plot!(p; left_margin=16Plots.mm)
    append_figure_to_layer!(layout, p, "Data")
    target = by_id(XML.root(layout.doc), "data")
    svg = only(n for n in elements(target) if XML.name(n) == "svg")
    canvas = only(canvas_bounds(target))
    @test all(n -> XML.attribute(n, "fill") != "#667788", elements(svg))
    @test occursin("fill=\"#667788\"", to_svg_buffer(p))
    # The guide and output layer both have non-identity transforms in the fixture.
    expected = [180, 170, 300, 266]
    @test all(isapprox.(diagonal_bounds(svg, canvas), expected; rtol=0, atol=0.3))
    @test canvas[1] < expected[1] && canvas[3] > expected[3]

    # The x-axis label "X" is rendered as a glyph path below the guide.
    xlabel = only(n for n in elements(svg) if XML.attribute(n, "fill") == "#ee1177")
    move_to = match(r"^M([\d.eE+-]+)\s+([\d.eE+-]+)", XML.attribute(xlabel, "d"))
    _, vy, _, vh = FigureFirst.parse_viewbox(XML.attribute(svg, "viewBox"))
    y = canvas[2] + (parse(Float64, move_to[2]) - vy) / vh * (canvas[4] - canvas[2])
    @test expected[4] < y < canvas[4]

    # Reusing the same object for whole-figure fitting replaces its previous mode.
    clear_fflayer!(layout, "Data")
    set_size_according_layout!(p, layout, key; fit=:figure)
    @test p[:size] == (360, 288)
    append_figure_to_layer!(layout, p, "Data")
    @test only(canvas_bounds(target)) ≈ expected
    @test_throws ArgumentError set_size_according_layout!(p, layout, key; fit=:invalid)
    multi = plot(plot(1:3), plot(1:3); layout=(1, 2))
    @test_throws ArgumentError set_size_according_layout!(multi, layout, key)
    @test_throws ArgumentError set_size_according_layout!(plot(1:3; proj=:polar), layout, key; fit=:plotarea)
    @test_throws ArgumentError set_size_according_layout!(plot(1:3, 1:3, 1:3), layout, key; fit=:plotarea)
end

@testset "Plot-area fitting with a colorbar and equal data scaling" begin
    layout = FigureLayout(TEMPLATE; dpi=300)
    p = heatmap([0, 1, 2], [0, 1], [1 2 3; 4 5 6]; xlims=(0, 2), ylims=(0, 1),
                widen=false, aspect_ratio=:equal, colorbar=true)
    plot!(p, [0, 2], [0, 1]; linecolor="#9234ab", label="")
    set_size_according_layout!(p, layout, ("fig", "a"); fit=:plotarea)
    @test_throws ArgumentError set_size_according_layout!(p, layout, ("overview", "a"); fit=:plotarea)
    append_figure_to_layer!(layout, p, "Data")
    target = by_id(XML.root(layout.doc), "data")
    svg = only(n for n in elements(target) if XML.name(n) == "svg")
    bounds = diagonal_bounds(svg, only(canvas_bounds(target)))
    @test all(isapprox.(bounds, [35, 43, 235, 143]; rtol=0, atol=0.3))
end
