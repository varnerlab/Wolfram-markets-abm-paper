# Draw Figures 1–5 and Supplementary Figure S1 from the source tables in figs/data.
# Run figure-data.jl and stylized-facts.jl first. Writes the PDFs to figs/ in the Julia output folder.
# Titles, explanations and captions belong in the LaTeX files, not in the artwork.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "PaperStyle.jl"))

readdata(name) = readtable(joinpath(FIGURE_DATA_DIR, name))

"""
    figure1()

Compile the approved TikZ drawing of Alice's decision. The drawing reads its two source tables
from paper-arxiv/figs/data, so it is compiled in a scratch folder where that path points to the
Julia tables.
"""
function figure1()

    source = joinpath(PAPER_ROOT, "studies", "figures", "investor-decision.tex")
    output = joinpath(FIGURE_DIR, "Fig1-Decision.pdf")
    mkpath(FIGURE_DIR)
    mktempdir() do scratch
        mkpath(joinpath(scratch, "paper-arxiv", "figs"))
        symlink(FIGURE_DATA_DIR, joinpath(scratch, "paper-arxiv", "figs", "data"))
        cp(source, joinpath(scratch, "investor-decision.tex"))
        log = IOBuffer()
        command = Cmd(`pdflatex -interaction=nonstopmode -halt-on-error investor-decision.tex`; dir=scratch)
        if !success(pipeline(command; stdout=log, stderr=log))
            error("pdflatex failed on investor-decision.tex:\n" * last(String(take!(log)), 2000))
        end
        cp(joinpath(scratch, "investor-decision.pdf"), output; force=true)
    end
    return output
end

"""
    figure2()

Median prices in the markets with the report. Panel a assigns each policy when the report starts;
panel b lets every market trade under stay or reverse until the report ends.
"""
function figure2()

    table = readdata("Fig2-price-percentiles.csv")
    table = table[table.news .== "earnings", :]
    fig = canvas(312)
    for (i, assigned) in enumerate((-60, 0))
        top = 12 + 147 * (i - 1)
        letter!(fig, 3, top - 5, "ab"[i:i])
        p = panel!(fig, 39, top, 420, 121; xlims=(-120, 120), ylims=(0, 120), xticks=-120:30:120, yticks=0:20:120,
                   xformatter=fixed, ylabel="Price (prior close = 100)",
                   xlabel=(i == 2 ? "Time from the end of the report (min)" : ""))
        shade!(fig, p, -60, 0)
        for policy in PLOT_POLICIES

            # Every market uses stay or reverse until its policy is assigned, so only that curve has a past.
            start = policy == "reference" ? -120 : assigned
            rows = sort(table[(table.assigned .== assigned) .& (table.policy .== policy) .&
                              (table.minute_from_report_end .>= start), :], :minute_from_report_end)
            curve!(fig, p, rows.minute_from_report_end, rows.median; color=POLICY_COLORS[policy],
                   style=POLICY_LINES[policy], width=1.35)
        end
        if i == 1
            key!(fig, p, 46, top + 78, vcat([("Report window", WINDOW_SHADE, :box)], policyentries()))
        end
    end
    return savefigure(fig, "Fig2-Prices")
end

"""
    probabilityscale!(fig, left, top, width)

The color scale of the transition probabilities, from 0 to 0.8, with its values underneath.
"""
function probabilityscale!(fig, left::Real, top::Real, width::Real)

    p = panel!(fig, left, top, width, 5; xlims=(0, 0.8), ylims=(0, 1), framestyle=:none, ticks=false)
    ramp = cgrad(PROBABILITY_COLORS)
    steps = range(0, 0.8; length=101)
    for j in 1:(length(steps)-1)
        rectangle!(fig, p, steps[j], steps[j+1], 0, 1; color=ramp[(steps[j] + steps[j+1]) / 1.6])
    end
    for value in 0:0.2:0.8
        label!(fig, left + width * value / 0.8, top + 10, fixed(value, 1); size=6, halign=:hcenter)
    end
    label!(fig, left - 5, top + 2.5, "Probability"; size=6, halign=:right)
    return fig
end

"""
    figure3()

The 30-minute transition matrices from ordinary trading, and which policy reached half recovery
first after the same decline. The forecast comparison is in Table `tab:forecast-hour`.
"""
function figure3()

    transitions = readdata("Fig3-transitions.csv")
    shares = readdata("Fig3-recovery-shares.csv")
    fig = canvas(268)
    bands = ("<75", "75–100", "100–125", "≥125")
    side = 116
    cell = side / 8
    top = 14
    for (i, policy) in enumerate(PLOT_POLICIES)
        left = 58 + 140 * (i - 1)
        rows = transitions[transitions.policy .== policy, :]
        P = zeros(8, 8)
        for r in eachrow(rows)
            P[r.initial_state, r.final_state] = r.probability
        end
        @assert isapprox(vec(sum(P; dims=2)), ones(8)) && maximum(P) <= 0.8

        # Rows run downward from below 75 to at least 125, and L before H within each price band.
        letter!(fig, left - 14, top - 7, "abc"[i:i])
        label!(fig, left - 4, top - 7, policyname(policy))
        p = panel!(fig, left, top, side, side; xlims=(0, 8), ylims=(0, 8), yflip=true, framestyle=:none, ticks=false)
        heatmap!(fig, 0.5:1:7.5, 0.5:1:7.5, P; subplot=p.k, c=cgrad(PROBABILITY_COLORS), clims=(0, 0.8),
                 colorbar=false, label="")
        for edge in (2, 4, 6)
            curve!(fig, p, [edge, edge], [0, 8]; color=:white, width=1)
            curve!(fig, p, [0, 8], [edge, edge]; color=:white, width=1)
        end
        for j in 1:8
            word = isodd(j) ? "L" : "H"
            label!(fig, left + (j - 0.5) * cell, top + side + 6, word; size=6, halign=:hcenter)
            label!(fig, left - 6, top + (j - 0.5) * cell, word; size=6, halign=:hcenter)
        end
        for (j, band) in enumerate(bands)
            label!(fig, left + (2j - 1) * cell, top + side + 14, band; size=6, halign=:hcenter)
            if i == 1
                label!(fig, left - 13, top + (2j - 1) * cell, band; size=6, halign=:right)
            end
        end
    end
    label!(fig, 6, top + side / 2, "Initial price and volume"; halign=:hcenter, rotation=90)
    label!(fig, 58 + 140 + side / 2, top + side + 25, "Price and volume 30 min later"; halign=:hcenter)
    probabilityscale!(fig, 58 + 280 + 14, top + side + 22, side - 18)

    # Which policy reached half recovery first, among the pairs that ended the report below their control.
    letter!(fig, 3, 180, "d")
    names = ["Stay or reverse", "Reverse", "Neither within 2 h"]
    p = panel!(fig, 87, 180, 372, 58; xlims=(0, 100), ylims=(-0.6, 2.6), yflip=true, xticks=0:20:100,
               yticks=(0:2, names), xlabel="Pairs in which each policy reached half recovery first (%)")
    colors = [POLICY_COLORS["reference"], POLICY_COLORS["reverse"], "#9DA4AA"]
    @assert shares.first == ["reference", "reverse", "neither"] "the bars must match their names"
    for (j, row) in enumerate(eachrow(shares))
        value, low, high = 100 * row.share, 100 * row.lower, 100 * row.upper
        rectangle!(fig, p, 0, value, j - 1.27, j - 0.73; color=colors[j], alpha=0.6)
        curve!(fig, p, [low, high], [j - 1, j - 1]; color=INK, width=0.9)
        for x in (low, high)
            curve!(fig, p, [x, x], [j - 1.13, j - 0.87]; color=INK, width=0.9)
        end
        xpoint, ypoint = topage(fig, p, high, j - 1)
        note!(fig, p, xpoint + 5, ypoint, @sprintf("%.1f%% (%d)", value, row.count))
    end
    return savefigure(fig, "Fig3-Forecasts")
end

"""
    figure4()

Extra shares traded per minute after the report, with 95% bands, for fixed and redrawn neighbors.
"""
function figure4()

    activity = readdata("Fig4-activity.csv")
    intervals = readdata("Fig4-volume-intervals.csv")
    fig = canvas(166)
    for (j, observers) in enumerate(OBSERVERS)
        left = 45 + 226 * (j - 1)
        letter!(fig, left - 35, 7, "ab"[j:j])
        p = panel!(fig, left, 14, 187, 118; xlims=(0, 120), ylims=(-110, 1750), xticks=0:30:120, yticks=0:500:1500,
                   yformatter=thousands, xlabel="Time from report end (min)",
                   ylabel=(j == 1 ? "Extra shares traded per minute" : ""))
        for policy in PLOT_POLICIES
            v = sort(activity[(activity.policy .== policy) .& (activity.observers .== observers), :], :minute)
            b = sort(intervals[(intervals.policy .== policy) .& (intervals.observers .== observers), :], :minute)
            @assert v.minute == 1:120 && b.minute == 1:120 && all(b.lower .<= v.volume .<= b.upper)
            band!(fig, p, v.minute, b.lower, b.upper; color=POLICY_COLORS[policy])
            curve!(fig, p, v.minute, v.volume; color=POLICY_COLORS[policy], style=POLICY_LINES[policy])
        end
        if j == 1
            key!(fig, p, left + 112, 20, policyentries())
        end
    end
    return savefigure(fig, "Fig4-Volume")
end

"""
    normaltail(x)

Percentage of a normal distribution farther than `x` standard deviations from its mean, by Simpson's rule.
"""
function normaltail(x::Real)

    steps = 2000
    stop = x + 12.0
    h = (stop - x) / steps
    density(z) = exp(-z^2 / 2) / sqrt(2π)
    total = density(x) + density(stop)
    for i in 1:(steps-1)
        total += density(x + i * h) * (isodd(i) ? 4 : 2)
    end
    return 100 * 2 * total * h / 3
end

"""
    figure5()

Growth rates and volume in the model's ordinary markets and in SPY. The shaded bands hold 95% of
the autocorrelations left when the minutes of each session are shuffled.
"""
function figure5()

    facts = readdata("Fig5-stylized-facts.csv")
    nulls = readdata("Fig5-null-bands.csv")
    histogram = readdata("Fig5-volume-histogram.csv")
    series = (("Model", MODEL_COLOR, :solid), ("SPY", SPY_COLOR, :dash))
    fig = canvas(286)
    lefts = (40, 196, 352)
    tops = (14, 155)
    for (i, name) in enumerate(["a", "b", "c", "d", "e", "f"])
        letter!(fig, lefts[mod1(i, 3)] - 37, tops[fld1(i, 3)] - 7, name)
    end

    # a: share of minutes beyond each size of move, on a log scale so the tails are visible.
    p = panel!(fig, lefts[1], tops[1], 110, 99; xlims=(0, 5), ylims=(0.01, 100), xticks=0:5, yscale=:log10,
               yticks=([0.01, 0.1, 1, 10, 100], ["0.01", "0.1", "1", "10", "100"]),
               xlabel="Absolute growth rate (SD units)", ylabel="Minutes beyond this size (%)")
    a = facts[facts.panel .== "a", :]
    x = 0:0.02:5
    normal = normaltail.(x)
    inside = normal .>= 0.01
    curve!(fig, p, x[inside], normal[inside]; color=GUIDE_GRAY, style=:dot, width=1)
    for (name, color, style) in series
        beyond = 100 .- a[!, name]
        inside = beyond .>= 0.01
        curve!(fig, p, a.x[inside], beyond[inside]; color=color, style=style, width=1.1)
    end
    key!(fig, p, 45, 86, [("Model", MODEL_COLOR, :solid), ("SPY", SPY_COLOR, :dash), ("Normal", GUIDE_GRAY, :dot)])

    # b, c, e: autocorrelation, with the band for shuffled minutes.
    settings = (("b", lefts[2], tops[1], "Autocorrelation of g", (-0.03, 0.03), -0.02:0.02:0.02, 2),
                ("c", lefts[3], tops[1], "Autocorrelation of |g|", (-0.05, 0.27), 0:0.1:0.2, 1),
                ("e", lefts[2], tops[2], "Autocorrelation of volume", (0, 1), 0:0.25:1, 2))
    for (name, left, top, title, limits, ticks, digits) in settings
        p = panel!(fig, left, top, 110, 99; xlims=(0, 50), ylims=limits, xticks=[1, 10, 20, 30, 40, 50], yticks=ticks,
                   yformatter=(y -> fixed(y, digits)), xlabel="Lag (min)", ylabel=title)
        if limits[1] < 0
            curve!(fig, p, [0, 50], [0, 0]; color=GUIDE_GRAY, width=0.6)
        end
        lines = facts[facts.panel .== name, :]
        null = nulls[nulls.panel .== name, :]
        for (column, color, style) in series
            band!(fig, p, null.x, null[!, column*"_low"], null[!, column*"_high"]; color=color, alpha=0.18)
        end
        for (column, color, style) in series
            curve!(fig, p, lines.x, lines[!, column]; color=color, style=style, width=1.1)
        end
    end

    # d: share of minutes in each tenth of a decade of volume, relative to the mean volume.
    p = panel!(fig, lefts[1], tops[2], 110, 99; xscale=:log10, xlims=(10^-2.5, 10), ylims=(0, 15), yticks=0:5:15,
               xticks=([0.01, 0.1, 1, 10], ["0.01", "0.1", "1", "10"]), xlabel="Volume / mean volume",
               ylabel="Minutes (%)")
    for (name, color, style) in series
        h = histogram[histogram.series .== name, :]
        inside = h.left .>= -2.5 - 1e-9
        for r in eachrow(h[inside .& (name == "Model"), :])
            rectangle!(fig, p, 10^r.left, 10^r.right, 0, r.share; color=color, alpha=0.2)
        end
        edges = 10.0 .^ vcat(h.left[inside], h.right[end])
        curve!(fig, p, edges, vcat(h.share[inside], h.share[end]); color=color, style=style, width=1.1, step=true)
    end

    # f: 10th, 50th and 90th percentiles of the same-minute correlation across samples.
    p = panel!(fig, lefts[3], tops[2], 110, 99; xlims=(-0.1, 0.35), xticks=-0.1:0.1:0.3, xformatter=(v -> fixed(v, 1)),
               ylims=(-0.55, 1.55), yticks=([1, 0], ["Model", "SPY"]), xlabel="Correlation of volume with |g|")
    curve!(fig, p, [0, 0], [-0.55, 1.55]; color=GUIDE_GRAY, width=0.6)
    f = facts[facts.panel .== "f", :]
    @assert f.x == [0.1, 0.5, 0.9] "panel f needs the 10th, 50th and 90th percentiles, in that order"
    interval!(fig, p, f.Model[2], f.Model[1], f.Model[3], 1; color=MODEL_COLOR)
    interval!(fig, p, f.SPY[2], f.SPY[1], f.SPY[3], 0; color=SPY_COLOR)
    return savefigure(fig, "Fig5-Stylized-facts")
end

"""
    supplementS1()

Paired price gaps, the wait for half recovery, and the policy contrasts with redrawn neighbors.
"""
function supplementS1()

    gaps = readdata("FigS1-gaps.csv")
    waiting = readdata("FigS1-waiting.csv")
    estimates = readdata("FigS1-estimates.csv")
    fig = canvas(406)

    # a and b: mean gap when the policy is assigned at the start and at the end of the report.
    for (name, left, assigned) in (("a", 40, -60), ("b", 280, 0))
        letter!(fig, left - 37, 7, name)
        p = panel!(fig, left, 14, 179, 112; xlims=(-60, 120), ylims=(-90, 5), xticks=-60:30:120, yticks=-80:20:0,
                   xformatter=fixed, yformatter=fixed, xlabel="Time from report end (min)", ylabel="Mean price gap")
        shade!(fig, p, -60, 0)
        for policy in PLOT_POLICIES
            rows = sort(gaps[(gaps.assigned .== assigned) .& (gaps.policy .== policy), :], :minute_from_report_end)
            curve!(fig, p, rows.minute_from_report_end, rows.gap_mean; color=POLICY_COLORS[policy],
                   style=POLICY_LINES[policy], width=1.25)
        end
        if name == "b"
            key!(fig, p, left + 100, 98, policyentries())
        end
    end

    # c: the lowest gap during the report and the gap when it ends.
    letter!(fig, 3, 163, "c")
    p = panel!(fig, 68, 170, 151, 92; xlims=(-120, 0), ylims=(-1.1, 2.45), yflip=true, xticks=-120:30:0, xformatter=fixed,
               yticks=(0:2, [policyname(q) for q in PLOT_POLICIES]), xlabel="Mean price gap")
    for (i, policy) in enumerate(PLOT_POLICIES)
        for (metric, offset, marker, open) in (("worst_gap", -0.13, :circle, false), ("gap_end", 0.13, :square, true))
            row = only(eachrow(estimates[(estimates.policy .== policy) .& (estimates.metric .== metric) .&
                                         (estimates.observers .== "fixed") .& (estimates.phase .== "report"), :]))
            interval!(fig, p, row.mean, row.lower, row.upper, i - 1 + offset; color=POLICY_COLORS[policy],
                      marker=marker, open=open)
        end
    end
    for (words, marker, open, x) in (("Minimum", :circle, false, 122), ("Report end", :square, true, 170))
        mx, my = todata(fig, p, x, 177)
        scatter!(fig, [mx], [my]; subplot=p.k, marker=marker, ms=3.6, markercolor=(open ? :white : INK),
                 markerstrokecolor=INK, markerstrokewidth=points(0.9), label="")
        note!(fig, p, x + 6, 177, words)
    end

    # d: share of the pairs that ended the report below their control and still await half recovery.
    letter!(fig, 243, 163, "d")
    p = panel!(fig, 280, 170, 179, 92; xlims=(0, 120), ylims=(0, 102), xticks=0:30:120, yticks=0:25:100,
               xlabel="Time from report end (min)", ylabel="Pairs still waiting (%)")
    for policy in PLOT_POLICIES
        rows = sort(waiting[waiting.policy .== policy, :], :minute)
        curve!(fig, p, rows.minute, rows.waiting_percent; color=POLICY_COLORS[policy], style=POLICY_LINES[policy],
               width=1.25, step=true)
    end

    # e and f: each contrast with fixed neighbors, redrawn neighbors, and the change between them.
    contrasts = (("e", 85, 134, "gap_end", "reference-neutral", (-80, 10), -80:20:0, "Difference in mean gap at report end"),
                 ("f", 280, 179, "waiting_minutes", "reverse-neutral", (-5, 85), 0:20:80, "Difference in mean wait (min)"))
    for (name, left, width, metric, policy, limits, ticks, title) in contrasts
        letter!(fig, name == "e" ? 3 : 243, 299, name)
        rownames = name == "e" ? ["Fixed", "Redrawn", "Redrawn minus fixed"] : ["", "", ""]
        p = panel!(fig, left, 306, width, 74; xlims=limits, ylims=(-0.55, 2.55), yflip=true, xticks=ticks,
                   xformatter=fixed, yticks=(0:2, rownames), xlabel=title)
        curve!(fig, p, [0, 0], [-0.55, 2.55]; color=GUIDE_GRAY, width=0.6)
        rows = (("fixed", :circle, false), ("sampled", :circle, true), ("sampled-fixed", :diamond, false))
        for (j, (observers, marker, open)) in enumerate(rows)
            row = only(eachrow(estimates[(estimates.policy .== policy) .& (estimates.metric .== metric) .&
                                         (estimates.observers .== observers), :]))
            @assert row.confidence == (j == 1 ? 0.975 : 0.95) "the primary contrasts use 97.5% intervals"
            interval!(fig, p, row.mean, row.lower, row.upper, j - 1; marker=marker, open=open)
        end
    end
    return savefigure(fig, "FigS1-Robustness")
end

if abspath(PROGRAM_FILE) == @__FILE__
    for draw in (figure1, figure2, figure3, figure4, figure5, supplementS1)
        println("wrote ", draw())
    end
end
