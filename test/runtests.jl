using Test
using FigureFirst
import LightXML as XML

ENV["GKSwstype"] = "100"  # Use GR's off-screen workstation.
using Plots
gr()

const TEMPLATE = joinpath(@__DIR__, "fixtures", "layout.svg")

function elements(el)
    result = [el]
    for child in XML.child_elements(el)
        append!(result, elements(child))
    end
    return result
end

by_id(el, id) = only(n for n in elements(el) if XML.attribute(n, "id") == id)

# Compute the embedded SVG canvas corners in the outer document's viewBox.
function canvas_bounds(el, transform = Float64[1 0 0; 0 1 0; 0 0 1])
    local_transform = XML.attribute(el, "transform")
    if !isnothing(local_transform)
        transform = transform * FigureFirst.parse_transform(local_transform)
    end
    if XML.name(el) == "svg"
        x, y, w, h = map(("x", "y", "width", "height")) do attr
            parse(Float64, something(XML.attribute(el, attr), "0"))
        end
        p = transform * [x, y, 1]
        q = transform * [x + w, y + h, 1]
        return [[p[1], p[2], q[1], q[2]]]
    end
    result = Vector{Float64}[]
    for child in XML.child_elements(el)
        append!(result, canvas_bounds(child, transform))
    end
    return result
end

function missing_references(svg)
    nodes = elements(svg)
    ids = Set(XML.attribute(n, "id") for n in nodes)
    referenced = Set{String}()
    for n in nodes
        href = XML.attribute(n, "href")
        if !isnothing(href) && startswith(href, "#")
            push!(referenced, href[2:end])
        end
        for value in values(XML.attributes_dict(n)), m in eachmatch(r"url\(#([^)]+)\)", value)
            push!(referenced, m.captures[1])
        end
    end
    return setdiff(referenced, ids)
end

@testset "Place complete Plots.jl figures in an Inkscape layout" begin
    template_before = read(TEMPLATE)
    layout = FigureLayout(TEMPLATE; hide_layers=["Layer 3"], dpi=300)

    x = 1:100
    p = plot(x, exp.(x ./ 10); legend=false)
    plot!(p; xlabel="x axis", ylabel="y axis")
    set_size_according_layout!(p, layout, ("fig", "a"); fit=:figure)
    @test p[:size] == (600, 300)  # 2 inches by 1 inch at 300 dpi

    q = plot(plot(x, sin.(x)), plot(x, cos.(x)); layout=(2, 1), legend=false)
    @test_throws ArgumentError append_figure_to_layer!(layout, q, "mpl_layer")
    @test_throws KeyError set_size_according_layout!(q, layout, ("fig", "missing"))
    set_size_according_layout!(q, layout, ("overview", "a"); fit=:figure)
    @test q[:size] == (360, 288)
    @test_throws ArgumentError append_figure_to_layer!(FigureLayout(TEMPLATE), p, "mpl_layer")

    # Append in the opposite order from sizing to catch shared placement state.
    append_figure_to_layer!(layout, q, "mpl_layer")
    append_figure_to_layer!(layout, p, "mpl_layer")
    mktempdir() do dir
        output = joinpath(dir, "figure.svg")
        save(layout, output)
        doc = XML.parse_file(output)
        try
            root = XML.root(doc)
            target = by_id(root, "data")
            boxes = canvas_bounds(target)
            @test length(boxes) == 2
            @test boxes[1] ≈ [180, 170, 300, 266]
            @test boxes[2] ≈ [35, 43, 235, 143]
            svgs = filter(n -> XML.name(n) == "svg", elements(target))
            @test length(svgs) == 2
            for svg in svgs
                # Inkscape measures the group's children in their own coordinates.
                # The enclosing group must supply the scale to guide units.
                viewport_size = [parse(Float64, XML.attribute(svg, key)) for key in ("width", "height")]
                @test viewport_size ≈ FigureFirst.parse_viewbox(XML.attribute(svg, "viewBox"))[3:4]
                @test any(n -> XML.name(n) in ("path", "polyline", "polygon"), elements(svg))
                @test isempty(missing_references(svg))
            end
            ids = filter(!isnothing, [XML.attribute(n, "id") for n in elements(root)])
            @test allunique(ids)
            @test occursin("Sample A", XML.content(by_id(root, "artwork")))
            @test XML.content(by_id(root, "panel-label")) == "(a)  control"
            style = XML.attribute(by_id(root, "guides"), "style")
            @test occursin(r"display\s*:\s*none", style)
            @test occursin("opacity:0.8", style)
        finally
            XML.free(doc)
        end

        # The named target marker must survive clearing for a subsequent export.
        clear_fflayer!(layout, "mpl_layer")
        append_figure_to_layer!(layout, p, "mpl_layer")
        @test_throws ArgumentError append_figure_to_layer!(layout, q, "New layer")
        append_figure_to_layer!(layout, q, "Artwork")
        save(layout, output)
        doc = XML.parse_file(output)
        try
            root = XML.root(doc)
            @test only(canvas_bounds(by_id(root, "data"))) ≈ [35, 43, 235, 143]
            @test only(canvas_bounds(by_id(root, "artwork"))) ≈ [180, 170, 300, 266]
        finally
            XML.free(doc)
        end
    end
    @test read(TEMPLATE) == template_before
end

include("transparency.jl")
include("page_size.jl")
include("layers.jl")
include("slots.jl")
include("plotarea.jl")
