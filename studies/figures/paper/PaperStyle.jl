# The look of the paper's figures, drawn with Plots.jl and its GR backend.
# Positions, lengths, line widths and fonts are given in printed points for a figure as wide as the
# text (468 pt, 6.5 in). Plots lays out 100 units per inch instead of 72, so the page is drawn 100/72
# larger; the paper includes each figure at the text width, which brings every length back to size.
using Plots
gr()

const PAGE_WIDTH = 468
const PAGE_SCALE = 100 / 72
const FONT = "Arial"
const FONT_BOLD = "Arial Bold"
const TEXT_SIZE = 7

# Neutral inks, the report-window shade, and one color and line style per policy.
const INK = "#202020"
const AXIS_INK = "#373737"
const GUIDE_GRAY = "#8B8B8B"
const WINDOW_SHADE = "#EDE7DF"
const POLICY_COLORS = Dict("neutral" => "#137F73", "reference" => "#313D4A", "reverse" => "#B84C08")
const POLICY_LINES = Dict("neutral" => :solid, "reference" => :dash, "reverse" => :dot)
const MODEL_COLOR = "#215F91"
const SPY_COLOR = "#A54C24"
const PROBABILITY_COLORS = ["#F3F5F5", "#B9DFD9", "#67B4A9", "#197B72", "#08434B"]

# Dash and gap lengths in printed points. Plots' own dashes print too long for narrow panels.
const DASH_PATTERN = (4.8, 2.8)

"""
    PanelBox

A panel's subplot number and its plotting area in points from the top left corner of the page.
"""
struct PanelBox
    k::Int
    left::Float64
    top::Float64
    width::Float64
    height::Float64
end

"""
    points(w)

Convert a line width in printed points to the width Plots expects.
"""
points(w::Real) = w * PAGE_SCALE

"""
    canvas(height)

A blank page `PAGE_WIDTH` points wide and `height` points tall. Its data coordinates are points
from the top left corner, so labels can be placed directly.
"""
function canvas(height::Real)

    fig = plot(; size=(PAGE_WIDTH * PAGE_SCALE, height * PAGE_SCALE), framestyle=:none, grid=false,
               legend=false, ticks=false, xlims=(0, PAGE_WIDTH), ylims=(0, height), yflip=true,
               margin=-2Plots.mm, fontfamily=FONT, background_color=:white)

    # Without this, Plots widens the page margins to fit the tick labels of the panels.
    fig[:force_minpad] = (0Plots.mm, 0Plots.mm, 0Plots.mm, 0Plots.mm)
    return fig
end

"""
    panel!(fig, left, top, width, height; options...) -> PanelBox

Add a panel whose plotting area is the given box in points. Tick labels and axis titles are drawn
outside the box. Set the axis limits here, because keys, dashes and interval caps depend on them.
"""
function panel!(fig, left::Real, top::Real, width::Real, height::Real; options...)

    k = length(fig.subplots) + 1
    box = bbox(left * Plots.pt, top * Plots.pt, width * Plots.pt, height * Plots.pt)
    plot!(fig, [NaN], [NaN]; inset=(1, box), subplot=k, label="", framestyle=:axes, grid=false, legend=false,
          fontfamily=FONT, guidefontsize=TEXT_SIZE, tickfontsize=TEXT_SIZE, tick_direction=:out,
          foreground_color_axis=AXIS_INK, foreground_color_text=INK, foreground_color_guide=INK, options...)
    return PanelBox(k, left, top, width, height)
end

"""
    axisposition(axis, value)

Position of a value along an axis as a fraction from its low limit, on the axis's own scale.
"""
function axisposition(axis, value::Real)
    low, high = Plots.axis_limits(axis.sps[1], axis[:letter])
    if axis[:scale] == :log10
        return (log10(value) - log10(low)) / (log10(high) - log10(low))
    end
    return (value - low) / (high - low)
end

"""
    axisvalue(axis, fraction)

The value at a given fraction of the way along an axis, the inverse of `axisposition`.
"""
function axisvalue(axis, fraction::Real)
    low, high = Plots.axis_limits(axis.sps[1], axis[:letter])
    if axis[:scale] == :log10
        return 10^(log10(low) + fraction * (log10(high) - log10(low)))
    end
    return low + fraction * (high - low)
end

"""
    topage(fig, p, x, y)

The page position, in points from the top left, of the data point (x, y) in panel `p`.
"""
function topage(fig, p::PanelBox, x::Real, y::Real)
    sp = fig[p.k]
    fx = axisposition(sp[:xaxis], x)
    fy = axisposition(sp[:yaxis], y)
    down = sp[:yaxis][:flip] ? fy : 1 - fy
    return p.left + fx * p.width, p.top + down * p.height
end

"""
    todata(fig, p, xpoint, ypoint)

The data coordinates in panel `p` of a page position in points, the inverse of `topage`.
"""
function todata(fig, p::PanelBox, xpoint::Real, ypoint::Real)
    sp = fig[p.k]
    fx = (xpoint - p.left) / p.width
    down = (ypoint - p.top) / p.height
    fy = sp[:yaxis][:flip] ? down : 1 - down
    return axisvalue(sp[:xaxis], fx), axisvalue(sp[:yaxis], fy)
end

"""
    dashes(xs, ys, pattern=DASH_PATTERN) -> (xs, ys)

Split a polyline, in page points, into dashes separated by `NaN` breaks. The pattern gives the
dash and gap lengths along the line.
"""
function dashes(xs::AbstractVector, ys::AbstractVector, pattern=DASH_PATTERN)

    outx = Float64[]
    outy = Float64[]
    on = true                 # start with a dash
    left = pattern[1]         # length left in the current dash or gap
    for i in 1:(length(xs)-1)

        # Start a new piece after a break in the data.
        if !(isfinite(xs[i]) && isfinite(ys[i]) && isfinite(xs[i+1]) && isfinite(ys[i+1]))
            push!(outx, NaN)
            push!(outy, NaN)
            on = true
            left = pattern[1]
            continue
        end
        if on && (isempty(outx) || isnan(outx[end]))
            push!(outx, xs[i])
            push!(outy, ys[i])
        end

        # Walk along the segment, switching between dash and gap when each runs out.
        dx = xs[i+1] - xs[i]
        dy = ys[i+1] - ys[i]
        total = hypot(dx, dy)
        travelled = 0.0
        while total - travelled > left
            travelled += left
            x = xs[i] + dx * travelled / total
            y = ys[i] + dy * travelled / total
            if on
                push!(outx, x, NaN)
                push!(outy, y, NaN)
            else
                push!(outx, x)
                push!(outy, y)
            end
            on = !on
            left = on ? pattern[1] : pattern[2]
        end
        left -= total - travelled
        if on
            push!(outx, xs[i+1])
            push!(outy, ys[i+1])
        end
    end
    return outx, outy
end

"""
    curve!(fig, p, x, y; color, style=:solid, width=1.2, step=false)

Draw a line in panel `p`. Dashed lines use `DASH_PATTERN`; with `step=true` each value holds until
the next `x`.
"""
function curve!(fig, p::PanelBox, x, y; color, style::Symbol=:solid, width::Real=1.2, step::Bool=false)

    xs = Float64.(collect(x))
    ys = Float64.(collect(y))
    if step
        stairs_x = Float64[]
        stairs_y = Float64[]
        for i in 1:length(xs)
            if i > 1
                push!(stairs_x, xs[i])
                push!(stairs_y, ys[i-1])
            end
            push!(stairs_x, xs[i])
            push!(stairs_y, ys[i])
        end
        xs, ys = stairs_x, stairs_y
    end
    if style == :dash
        page = [topage(fig, p, xs[i], ys[i]) for i in eachindex(xs)]
        dx, dy = dashes(first.(page), last.(page))
        data = [isnan(dx[i]) ? (NaN, NaN) : todata(fig, p, dx[i], dy[i]) for i in eachindex(dx)]
        xs, ys = first.(data), last.(data)
        style = :solid
    end
    plot!(fig, xs, ys; subplot=p.k, color=color, linestyle=style, lw=points(width), label="")
    return fig
end

"""
    band!(fig, p, x, low, high; color, alpha=0.15)

Shade the area between two curves.
"""
function band!(fig, p::PanelBox, x, low, high; color, alpha::Real=0.15)
    plot!(fig, collect(x), collect(low); fillrange=collect(high), subplot=p.k, color=color, fillalpha=alpha,
          linealpha=0, lw=0, label="")
    return fig
end

"""
    rectangle!(fig, p, x1, x2, y1, y2; color, alpha=1.0)

A filled rectangle without an outline, in the panel's data coordinates.
"""
function rectangle!(fig, p::PanelBox, x1::Real, x2::Real, y1::Real, y2::Real; color, alpha::Real=1.0)
    plot!(fig, Shape([x1, x2, x2, x1], [y1, y1, y2, y2]); subplot=p.k, color=color, fillalpha=alpha, lw=0,
          linealpha=0, linecolor=color, label="")
    return fig
end

"""
    shade!(fig, p, x1, x2)

Shade the report window from `x1` to `x2` across the whole panel height.
"""
function shade!(fig, p::PanelBox, x1::Real, x2::Real)
    low, high = Plots.axis_limits(fig[p.k], :y)
    return rectangle!(fig, p, x1, x2, low, high; color=WINDOW_SHADE)
end

"""
    interval!(fig, p, value, low, high, y; color=INK, marker=:circle, open=false, cap=2.2)

A point estimate with a horizontal interval and end caps `cap` points tall on each side. Open
markers have a white center.
"""
function interval!(fig, p::PanelBox, value::Real, low::Real, high::Real, y::Real; color=INK,
                   marker::Symbol=:circle, open::Bool=false, cap::Real=2.2)

    @assert low <= value <= high
    plot!(fig, [low, high], [y, y]; subplot=p.k, color=color, lw=points(0.9), label="")
    for x in (low, high)
        xpoint, ypoint = topage(fig, p, x, y)
        _, top = todata(fig, p, xpoint, ypoint - cap)
        _, bottom = todata(fig, p, xpoint, ypoint + cap)
        plot!(fig, [x, x], [top, bottom]; subplot=p.k, color=color, lw=points(0.9), label="")
    end
    scatter!(fig, [value], [y]; subplot=p.k, marker=marker, ms=3.6, markercolor=(open ? :white : color),
             markerstrokecolor=color, markerstrokewidth=points(0.9), label="")
    return fig
end

"""
    letter!(fig, x, y, name)

A bold panel letter centered vertically at `y`, starting at `x`, in points from the top left.
"""
function letter!(fig, x::Real, y::Real, name::AbstractString)
    annotate!(fig, x, y, text(name, 8, FONT_BOLD, :left, :vcenter, INK); subplot=1)
    return fig
end

"""
    label!(fig, x, y, words; size=TEXT_SIZE, halign=:left, rotation=0, color=INK)

Text placed in points from the top left of the page. The rotation is in degrees.
"""
function label!(fig, x::Real, y::Real, words::AbstractString; size::Integer=TEXT_SIZE, halign::Symbol=:left,
                rotation::Real=0, color=INK)
    annotate!(fig, x, y, text(words, size, FONT, halign, :vcenter, Float64(rotation), color); subplot=1)
    return fig
end

"""
    note!(fig, p, xpoint, ypoint, words; halign=:left, size=TEXT_SIZE, color=INK)

Text inside a panel at a page position in points, drawn over the panel's data.
"""
function note!(fig, p::PanelBox, xpoint::Real, ypoint::Real, words::AbstractString; halign::Symbol=:left,
               size::Integer=TEXT_SIZE, color=INK)
    x, y = todata(fig, p, xpoint, ypoint)
    annotate!(fig, x, y, text(words, size, FONT, halign, :vcenter, 0.0, color); subplot=p.k)
    return fig
end

"""
    key!(fig, p, xpoint, ypoint, entries; spacing=9.5, sample=16)

A legend inside panel `p`, starting at a page position in points. Each entry is `(label, color,
style)`, where the style is `:solid`, `:dash`, `:dot`, or `:box` for a shaded region.
"""
function key!(fig, p::PanelBox, xpoint::Real, ypoint::Real, entries; spacing::Real=9.5, sample::Real=16)

    for (i, (words, color, style)) in enumerate(entries)
        y = ypoint + (i - 1) * spacing
        if style == :box
            x1, y1 = todata(fig, p, xpoint, y - 3)
            x2, y2 = todata(fig, p, xpoint + sample, y + 3)
            rectangle!(fig, p, x1, x2, y1, y2; color=color)
        else
            ends = [todata(fig, p, x, y) for x in range(xpoint, xpoint + sample; length=33)]
            curve!(fig, p, first.(ends), last.(ends); color=color, style=style, width=1.25)
        end
        note!(fig, p, xpoint + sample + 4, y, words)
    end
    return fig
end

"""
    policyentries()

Legend entries for the three policies, in the order the figures list them.
"""
policyentries() = [(policyname(p), POLICY_COLORS[p], POLICY_LINES[p]) for p in PLOT_POLICIES]

"""
    fixed(x, digits=0)

A number with a fixed number of decimals and a typographic minus sign, for example −0.02.
"""
function fixed(x::Real, digits::Integer=0)
    rounded = round(x; digits=digits)
    words = Printf.format(Printf.Format("%.$(digits)f"), abs(rounded))
    return (rounded < 0 ? "−" : "") * words
end

"""
    thousands(x)

A whole number with a comma between groups of three digits, for example 1,500.
"""
function thousands(x::Real)
    digits = string(round(Int, abs(x)))
    groups = String[]
    while length(digits) > 3
        pushfirst!(groups, digits[end-2:end])
        digits = digits[1:end-3]
    end
    pushfirst!(groups, digits)
    return (x < 0 ? "−" : "") * join(groups, ",")
end

"""
    savefigure(fig, name)

Write the figure as a PDF in the figure folder and return its path.
"""
function savefigure(fig, name::AbstractString)
    mkpath(FIGURE_DIR)
    path = joinpath(FIGURE_DIR, name * ".pdf")
    savefig(fig, path)
    return path
end
