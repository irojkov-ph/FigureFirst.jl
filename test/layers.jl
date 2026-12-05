@testset "Resolve Inkscape plot layers" begin
    mktempdir() do dir
        template = joinpath(dir, "layers.svg")
        guides = """
            <g><ff:figure ff:name="fig"/>
              <rect width="200" height="150"><ff:axis ff:name="a"/></rect>
            </g>
            """
        function write_template(groups)
            write(template, """
                <svg xmlns="http://www.w3.org/2000/svg"
                     xmlns:i="http://www.inkscape.org/namespaces/inkscape"
                     xmlns:ff="http://flyranch.github.io/figurefirst/"
                     width="300" height="200">
                  $guides
                  $groups
                </svg>
                """)
            return FigureLayout(template)
        end

        layout = write_template("""
            <g i:groupmode="layer" i:label="Lower" id="lower">
              <ff:targetlayer ff:name="Top"/>
              <g i:groupmode="layer" i:label="Repeated"><ff:targetlayer ff:name="Old"/></g>
            </g>
            <g id="legacy"><ff:targetlayer ff:name="Legacy output"/></g>
            <g><g i:groupmode="layer" i:label="Top" id="top">
              <g i:groupmode="layer" i:label="Repeated"><ff:targetlayer ff:name="Old"/></g>
              <g i:groupmode="layer" i:label="Detail" id="detail"/>
            </g></g>
            <g i:label="Ordinary group"/>
            <g groupmode="layer" label="Top"/>
            """)
        p = plot(1:3; legend=false)
        set_size_according_layout!(p, layout, ("fig", "a"))
        count_plots(id) = length(canvas_bounds(by_id(XML.root(layout.doc), id)))

        append_figure_to_layer!(layout, p, "Top")
        @test count_plots("lower") == 0  # The earlier alias also reads "Top".
        @test count_plots("top") == 1
        append_figure_to_layer!(layout, p)
        @test count_plots("top") == 2
        @test count_plots("detail") == 0
        append_figure_to_layer!(layout, p; layer_name="Detail")
        @test count_plots("detail") == 1
        append_figure_to_layer!(layout, p, "Legacy output")
        @test count_plots("legacy") == 1

        before = string(layout.doc)
        for name in ("Missing", "Ordinary group", "Repeated", "Old")
            @test_throws ArgumentError append_figure_to_layer!(layout, p, name)
        end
        @test string(layout.doc) == before

        bare = write_template("<g i:label=\"Unmarked\"/>")
        set_size_according_layout!(p, bare, ("fig", "a"))
        @test_throws ArgumentError append_figure_to_layer!(bare, p)
    end
end
