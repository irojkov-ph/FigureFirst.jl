@testset "Rectangle names and legacy figure groups" begin
    mktempdir() do dir
        file = joinpath(dir, "rectangles.svg")
        rect(name, width) = """<rect x="7" y="11" width="$width" height="50"><ff:axis ff:name="$name"/></rect>"""
        function template(guides)
            write(file, """
                <svg xmlns="http://www.w3.org/2000/svg" width="400" height="200"
                     xmlns:ff="http://flyranch.github.io/figurefirst/"
                     xmlns:i="http://www.inkscape.org/namespaces/inkscape">
                  <g>$guides</g>
                  <g id="data" i:groupmode="layer" i:label="Data"/>
                </svg>
                """)
            FigureLayout(file; dpi=96)
        end

        p = plot(1:3)
        layout = template(rect("a", 200))
        @test collect(keys(layout.slots)) == ["a"]
        for id in ("a", ("fig", "a"), ("none", "a"))
            @test set_size_according_layout!(p, layout, id; fit=:figure) === p
            @test p[:size] == (200, 50)
        end
        append_figure_to_layer!(layout, p, "Data")
        @test only(canvas_bounds(by_id(XML.root(layout.doc), "data"))) ≈ [7, 11, 207, 61]
        @test_throws KeyError set_size_according_layout!(p, layout, "missing")
        @test_throws KeyError set_size_according_layout!(p, layout, ("missing", "a"))

        grouped = """<g><ff:figure ff:name="fig"/>$(rect("a", 100))$(rect("b", 300))</g>"""
        mixed = template(rect("a", 200) * grouped)
        @test_throws ArgumentError set_size_according_layout!(p, mixed, "a")
        set_size_according_layout!(p, mixed, ("fig", "a"); fit=:figure)
        @test p[:size] == (100, 50)
        set_size_according_layout!(p, mixed, "b"; fit=:figure)
        @test p[:size] == (300, 50)
        @test_throws ArgumentError template(rect("a", 100) * rect("a", 200))
    end
end
