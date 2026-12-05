@testset "Transparent embedded plot" begin
    # Give every background a distinct color so an opaque subplot or legend
    # is detectable even when the canvas itself is transparent.
    options = (framestyle=:none, grid=false, background_color_legend=:lime)
    a = plot([1, 2]; options..., background_color_inside=:yellow, linecolor=:red,
             fillrange=0, fillcolor=:white, fillalpha=0.5)
    b = plot([2, 1]; options..., background_color_inside=:cyan, linecolor=:red)
    p = plot(a, b; layout=(1, 2), background_color_outside=:magenta)
    layout = FigureLayout(TEMPLATE)
    set_size_according_layout!(p, layout, ("fig", "a"); fit=:figure)
    append_figure_to_layer!(layout, p, "mpl_layer")

    nodes = elements(by_id(XML.root(layout.doc), "data"))
    opaque_fills = Set(XML.attribute(n, "fill") for n in nodes
                       if parse(Float64, something(XML.attribute(n, "fill-opacity"), "1")) == 1)
    backgrounds = ["#ff00ff", "#ffff00", "#00ffff", "#00ff00"]
    @test isdisjoint(opaque_fills, [backgrounds; "#ffffff"])
    @test any(n -> XML.attribute(n, "fill") == "#ffffff" &&
                   XML.attribute(n, "fill-opacity") == "0.5", nodes)
    @test Plots.current() === p
    # A standalone export of the same plot should still have its original colors.
    standalone = to_svg_buffer(p)
    @test all(color -> occursin("fill=\"$color\"", standalone), backgrounds)
end
