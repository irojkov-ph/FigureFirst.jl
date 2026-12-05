# Read the two PNG chunks that describe the physical page, without an image decoder.
function png_page(path)
    open(path) do io
        @test read(io, 8) == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
        pixels = density = nothing
        while !eof(io)
            size = Int(ntoh(read(io, UInt32)))
            kind = String(read(io, 4))
            next_chunk = position(io) + size + 4  # skip through the CRC
            if kind == "IHDR"
                pixels = (ntoh(read(io, UInt32)), ntoh(read(io, UInt32)))
            elseif kind == "pHYs"
                density = (ntoh(read(io, UInt32)), ntoh(read(io, UInt32)), read(io, UInt8))
            elseif kind == "IDAT"
                break  # pHYs must precede image data
            end
            seek(io, next_chunk)
        end
        return pixels, density
    end
end

@testset "Preserve the SVG page in PNG and PDF" begin
    if isnothing(Sys.which("rsvg-convert")) && isnothing(Sys.which("inkscape"))
        @test_skip "Page export requires rsvg-convert or Inkscape"
    else
        mktempdir() do dir
            # The artwork and hidden guides have very different bounds from the page.
            # CSS px and a viewBox-only document have a physical scale of 96 px/in.
            cases = [
                ("fractional mm", "width=\"43.21mm\" height=\"21.62mm\"", (43.21, 21.62)),
                ("CSS pixels", "width=\"120px\" height=\"65px\"", (120, 65) .* (25.4 / 96)),
                ("viewBox only", "", (100, 50) .* (25.4 / 96)),
            ]
            for (name, dimensions, page_mm) in cases
                @testset "$name" begin
                    input = joinpath(dir, "layout.svg")
                    write(input, """
                        <svg xmlns="http://www.w3.org/2000/svg"
                             xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape"
                             $dimensions viewBox="10 -5 100 50">
                          <rect x="90" y="25" width="4" height="3"/>
                          <g inkscape:groupmode="layer" inkscape:label="Guides">
                            <rect x="-200" y="-100" width="500" height="400"/>
                          </g>
                        </svg>
                        """)
                    layout = FigureLayout(input; dpi=300, hide_layers=["Guides"])
                    png = joinpath(dir, "page.png")
                    for dpi in (96, 500)
                        if dpi == 96
                            save(layout, png)
                        else
                            save(layout, png; dpi=dpi)
                        end
                        pixels, density = png_page(png)
                        @test pixels == round.(Int, page_mm .* (dpi / 25.4))
                        per_metre = round(Int, dpi / 0.0254)
                        @test density == (per_metre, per_metre, 1)
                    end

                    pdf = joinpath(dir, "page.pdf")
                    save(layout, pdf)
                    pdfinfo = Sys.which("pdfinfo")
                    if isnothing(pdfinfo)
                        @test_skip "Reading PDF page boxes requires pdfinfo"
                    else
                        info = read(`$pdfinfo -box $pdf`, String)
                        expected = [0.0, 0.0, (page_mm .* (72 / 25.4))...]
                        for box_name in ("MediaBox", "CropBox")
                            line = only(filter(s -> startswith(s, box_name * ":"), split(info, '\n')))
                            box = parse.(Float64, split(line)[2:end])
                            # pdfinfo rounds box coordinates to two decimal places.
                            @test all(isapprox.(box, expected; rtol=0, atol=0.0051))
                        end
                    end
                end
            end
        end
    end
end
