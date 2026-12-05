function _inkscape_pdf(inkscape, svg, destination, layout)
    dir = dirname(abspath(destination))
    original = joinpath(dir, "inkscape.pdf")
    run(`$inkscape --export-area-page --export-type=pdf --export-filename=$original $svg`)

    # Inkscape 1.4 can stretch the artwork independently in x and y to
    # fit a PDF page rounded up to whole points. Measure its actual page.
    gs = Ghostscript_jll.gs()
    measure = """
        (inkscape.pdf) (r) file runpdfbegin
        pdfpagecount =
        1 pdfgetpage /MediaBox get { = } forall
        runpdfend
        """
    query = `$gs -q -dBATCH -dNODISPLAY -dSAFER --permit-file-read=inkscape.pdf -c $measure`
    pages, x0, y0, x1, y1 = parse.(Float64, split(read(Cmd(query; dir), String)))
    page = (x1 - x0, y1 - y0)
    expected = (layout.svg_width_mm, layout.svg_height_mm) .* (72 / 25.4)

    # FigureLayout describes one SVG canvas. Keep separate Inkscape pages
    # intact, and pass through exports that already have the requested size.
    if pages != 1 || all(isapprox.(page, expected; atol=0.0005, rtol=0))
        mv(original, destination)
        return
    end

    width, height = expected
    sx, sy = expected ./ page
    # pdfwrite's default MediaBox is rounded to hundredths of a point.
    setup = """
        << /BeginPage {
            pop $sx $sy scale
            [ /MediaBox [0 0 $width $height] /PAGE pdfmark
        } >> setpagedevice
        """
    adjust = `$gs -q -dBATCH -dNOPAUSE -dSAFER -sDEVICE=pdfwrite -dFIXEDMEDIA -dAutoRotatePages=/None
              -dDEVICEWIDTHPOINTS=$width -dDEVICEHEIGHTPOINTS=$height -sOutputFile=normalized.pdf
              -c $setup -f inkscape.pdf`
    run(Cmd(adjust; dir))
    mv(joinpath(dir, "normalized.pdf"), destination)
end
