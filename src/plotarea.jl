# In a Cartesian GR render the plot-area background is the first painted
# element when the outer background is transparent. The backend draws it
# after reserving space for colorbars and legends and applying the aspect ratio.
const _PLOTAREA_MARKER = "#124578"

function _check_plotarea(p::Plots.Plot)
    p.backend isa Plots.GRBackend ||
        throw(ArgumentError("fit=:plotarea requires the GR backend. Use fit=:figure to fit the whole canvas."))
    # Plots appends a separate title-only subplot when plot_title is used.
    n = length(p.subplots)
    (n == 1 || (n == 2 && get(p, :plot_titleindex, 0) == 2)) ||
        throw(ArgumentError("fit=:plotarea requires one data subplot per guide. Use fit=:figure to place all subplots together."))
    sp = first(p.subplots)
    (Plots.is3d(sp) || Plots.ispolar(sp)) &&
        throw(ArgumentError("fit=:plotarea requires a two-dimensional Cartesian subplot. Use fit=:figure to fit the whole canvas."))
    return nothing
end

function _read_plotarea(svg)
    for el in child_elements(svg)
        tag = LightXML.name(el)
        tag in ("defs", "title", "desc", "metadata") && continue
        # Check only the first painted element. A later series or annotation
        # may legitimately use the same color, even for a rectangle.
        tag == "path" && attribute(el, "fill") == _PLOTAREA_MARKER || break
        # GR's fillrect writes four corners as M x y L x y L x y L x y Z,
        # starting at the lower left in the SVG's top-down coordinate system.
        path = something(attribute(el, "d"), "")
        coords = split(strip(path), r"[\s,MLZ]+"; keepempty=false)
        length(coords) == 8 || break
        left, bottom, right, bottom2, right2, top, left2, top2 = parse.(Float64, coords)
        (left, bottom, right, top) == (left2, bottom2, right2, top2) || break
        all(isfinite, (left, right, top, bottom)) && right > left && bottom > top || break
        return (left, top, right - left, bottom - top)
    end
    throw(ArgumentError("Could not measure a rectangular GR plot area in the rendered SVG"))
end

function _measure_plotarea(p)
    doc = parse_string(to_svg_buffer(p))
    try
        svg = root(doc)
        area = _read_plotarea(svg)
        canvas = _svg_viewbox!(svg, p)
        # GR's SVG viewBox units can differ from Plots' canvas pixels.
        w, h = p[:size]
        return area, (area[3] * w / canvas[3], area[4] * h / canvas[4])
    finally
        free(doc)
    end
end

function _fit_plotarea(p, target, dpi)
    _check_plotarea(p)
    fitted = _transparent_plot(p)
    fitted[:dpi] = dpi
    fitted[:size] = max.(p[:size], target)
    sp = first(fitted.subplots)
    Plots.attr!(sp; background_color_inside=Plots.plot_color(_PLOTAREA_MARKER))

    # Estimate the space used by labels and decorations without including
    # blank space introduced by a fixed aspect ratio on the original canvas.
    if Plots.get_aspect_ratio(sp) !== :none
        aspect = sp[:aspect_ratio]
        sp[:aspect_ratio] = :none
        _, measured = _measure_plotarea(fitted)
        fitted[:size] = max.(1, round.(Int, fitted[:size] .- measured .+ target))
        sp[:aspect_ratio] = aspect
    end

    # Keep the measured margins and add the requested data width and height.
    # GR may recalculate ticks, legends and colorbars after a size change.
    previous = (0.0, 0.0)
    for _ in 1:12
        area, measured = _measure_plotarea(fitted)
        delta = target .- measured
        if maximum(abs, delta) <= 1
            # Render the delivered SVG with a truly transparent background.
            # Some series also use the inside color, e.g. for missing cells.
            Plots.attr!(sp; background_color_inside=Plots.plot_color(:transparent))
            return fitted, area
        end
        maximum(abs, measured .- previous) < 0.1 && break
        previous = measured
        fitted[:size] = max.(1, fitted[:size] .+ round.(Int, delta))
    end
    throw(ArgumentError("Could not fit the GR data area to the guide. Check that the guide's aspect ratio is compatible with the plot's axis limits and aspect_ratio."))
end
