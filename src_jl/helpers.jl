# helpers.jl — Matplotlib axes formatting helpers (Julia analogue of mpl_functions.py)

using PyPlot

# ---------------------------------------------------------------------------
# Spine management
# ---------------------------------------------------------------------------

"""
    adjust_spines!(ax; spines=["left","bottom"], smart_bounds=false,
                   linewidth=nothing, color="black", tick_length=4.0,
                   tick_direction="out")

Dickinson-style axes formatting: show only the requested spines and position
them away from the data range.  All other spines are hidden.

# Arguments
- `ax`:             a matplotlib `Axes` object (obtained from `layout.axes[key].axis`)
- `spines`:         list of spine names to keep visible; valid values are
                    `"left"`, `"right"`, `"top"`, `"bottom"`
- `smart_bounds`:   if `true`, set `spine.set_smart_bounds(true)` so the
                    spine only spans the range of the data
- `linewidth`:      if provided, set spine and tick linewidth
- `color`:          spine and tick color
- `tick_length`:    major tick length in points
- `tick_direction`: `"in"`, `"out"`, or `"inout"`
"""
function adjust_spines!(ax;
                        spines::Vector{String} = ["left", "bottom"],
                        smart_bounds::Bool = false,
                        linewidth = nothing,
                        color::String = "black",
                        tick_length::Float64 = 4.0,
                        tick_direction::String = "out")

    all_spines = ["left", "right", "top", "bottom"]
    for spine_name in all_spines
        spine = ax.spines[spine_name]
        if spine_name in spines
            spine.set_visible(true)
            spine.set_position(("outward", 0))
            spine.set_color(color)
            if smart_bounds
                spine.set_smart_bounds(true)
            end
            if linewidth !== nothing
                spine.set_linewidth(linewidth)
            end
        else
            spine.set_visible(false)
        end
    end

    # Configure ticks
    tick_kwargs = Dict{Symbol,Any}(
        :direction => tick_direction,
        :colors    => color,
        :length    => tick_length,
    )
    if linewidth !== nothing
        tick_kwargs[:width] = float(linewidth)
    end

    if "left" in spines || "right" in spines
        ax.yaxis.set_tick_params(; tick_kwargs...)
    else
        ax.yaxis.set_tick_params(left=false, right=false, labelleft=false)
    end

    if "bottom" in spines || "top" in spines
        ax.xaxis.set_tick_params(; tick_kwargs...)
    else
        ax.xaxis.set_tick_params(bottom=false, top=false, labelbottom=false)
    end

    return ax
end


"""
    kill_spines!(ax)

Hide all four spines and all ticks on `ax`.
"""
function kill_spines!(ax)
    for spine_name in ("left", "right", "top", "bottom")
        ax.spines[spine_name].set_visible(false)
    end
    ax.set_xticks([])
    ax.set_yticks([])
    return ax
end


"""
    kill_labels!(ax)

Remove all axis tick labels (but keep the ticks and spines).
"""
function kill_labels!(ax)
    ax.set_xticklabels([])
    ax.set_yticklabels([])
    return ax
end


# ---------------------------------------------------------------------------
# Font size
# ---------------------------------------------------------------------------

"""
    set_fontsize!(fig, fontsize)

Set the font size of every text element in a matplotlib figure.

Works by iterating `fig.findobj()` and calling `obj.set_fontsize(fontsize)`
on each object that supports it.
"""
function set_fontsize!(fig, fontsize::Real)
    for obj in fig.findobj()
        if hasproperty(obj, :set_fontsize) && !hasproperty(obj, :set_size_inches)
            try obj.set_fontsize(fontsize) catch end
        end
    end
    return fig
end


# ---------------------------------------------------------------------------
# SVG post-processing
# ---------------------------------------------------------------------------

"""
    fix_mpl_svg!(filename)

Apply post-processing fixes to a matplotlib-generated SVG file:
- Reduce the `stroke-miterlimit` from matplotlib's default (100000) to a
  reasonable value (10) to avoid rendering artifacts in some SVG viewers.

Modifies the file in-place.
"""
function fix_mpl_svg!(filename::String)
    content = read(filename, String)
    # Replace absurdly large miterlimit values set by matplotlib
    fixed = replace(content, r"stroke-miterlimit:\s*\d+(\.\d+)?" => "stroke-miterlimit:10")
    write(filename, fixed)
    return filename
end
