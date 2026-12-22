# Write the forecast table and the volume table as LaTeX from the source tables in figs/data.
# Run figure-data.jl first. Writes table-forecast-hour.tex and table-volume-recovery.tex, and
# tables-preview.pdf to read the two tables on a page.
include(joinpath(@__DIR__, "PaperCommon.jl"))

const TABLE_DIR = joinpath(OUTPUT_DIR, "tables")

# LaTeX ends a table row with two backslashes.
const ROW_END = "\\\\"

readdata(name) = readtable(joinpath(FIGURE_DATA_DIR, name))

"""
    number(x, digits=1)

A number for a LaTeX table, with commas between groups of three digits and a proper minus sign.
"""
function number(x::Real, digits::Integer=1)

    words = Printf.format(Printf.Format("%.$(digits)f"), abs(round(x; digits=digits)))
    parts = split(words, ".")
    whole = replace(parts[1], r"(?<=[0-9])(?=(?:[0-9]{3})+$)" => ",")
    text = length(parts) == 2 ? whole * "." * parts[2] : whole
    if round(x; digits=digits) < 0
        return "\\(-\\)" * text
    end
    return text
end

"""
    withinterval(value, low, high, digits=1)

An estimate followed by its interval in brackets.
"""
function withinterval(value::Real, low::Real, high::Real, digits::Integer=1)
    return "$(number(value, digits)) [$(number(low, digits)), $(number(high, digits))]"
end

"""
    forecasttable() -> String

Forecast and simulated price shortfalls one hour after the report, with their differences.
"""
function forecasttable()

    table = readdata("Fig3-forecast-table.csv")
    start = unique(readdata("Fig3-forecasts.csv").start)
    @assert length(start) == 1 "every forecast must start from the same mean gap"
    lines = String[
        raw"\begin{table}[p]",
        raw"\centering",
        raw"\caption{\textbf{Forecast and simulated price shortfalls one hour after the report.} The " *
        raw"shortfall is the control price minus the price with the report, with the prior close set to " *
        raw"100, averaged over 200 pairs with fixed neighbors. All pairs traded under Stay or reverse " *
        raw"until the report ended and under the policy in each row afterward. Each forecast multiplies " *
        raw"the mean shortfall at report end, " * number(-start[1]) * raw", twice by the 30-minute decay " *
        raw"factor of the slowest-decaying eigenmode of the transition matrix fitted to ordinary trading under " *
        raw"that policy. Brackets give 95\% bootstrap intervals from 20,000 resamples. Simulated intervals " *
        raw"resample the 200 pairs, and forecast intervals also resample the 80 markets of ordinary trading.}",
        raw"\label{tab:forecast-hour}",
        raw"\small",
        raw"\begin{tabular*}{\linewidth}{@{\extracolsep{\fill}}lrrr@{}}",
        raw"\toprule",
        raw" & Forecast from & & Simulated" * ROW_END,
        raw"Policy after a fill & ordinary trading & Simulated & minus forecast" * ROW_END,
        raw"\midrule",
    ]

    # One row per policy, then the two contrasts between neighboring policies.
    for policy in PLOT_POLICIES
        r = only(eachrow(table[table.row .== policy, :]))
        cells = [policyname(policy), withinterval(r.forecast, r.forecast_low, r.forecast_high),
                 withinterval(r.simulated, r.simulated_low, r.simulated_high), withinterval(r.miss, r.miss_low, r.miss_high)]
        push!(lines, join(cells, " & ") * ROW_END)
    end
    push!(lines, raw"\midrule")
    for (key, label) in (("reverse minus reference", "Reverse minus Stay or reverse"),
                         ("reference minus neutral", "Stay or reverse minus Return to neutral"))
        r = only(eachrow(table[table.row .== key, :]))
        cells = [label, withinterval(r.forecast, r.forecast_low, r.forecast_high),
                 withinterval(r.simulated, r.simulated_low, r.simulated_high), ""]
        push!(lines, join(cells, " & ") * ROW_END)
    end
    push!(lines, raw"\bottomrule", raw"\end{tabular*}", raw"\end{table}")
    return join(lines, "\n")
end

"""
    volumetable() -> String

Volume in the two hours after the report, and the share of fills that were rapid repeats.
"""
function volumetable()

    table = readdata("Fig4-volume-table.csv")

    # The caption gives one bound that covers every interval of the rapid-repeat shares.
    widest = 0.0
    for arm in ("control", "report")
        share = table[!, "repeats_$(arm)"]
        widest = max(widest, maximum(table[!, "repeats_$(arm)_high"] .- share), maximum(share .- table[!, "repeats_$(arm)_low"]))
    end
    bound = number(ceil(10 * widest) / 10)
    lines = String[
        raw"\begin{table}[p]",
        raw"\centering",
        raw"\caption{\textbf{Trading in the two hours after the report.} Each row summarizes 200 matched " *
        raw"pairs that traded under Stay or reverse until the report ended and under the policy in that " *
        raw"row afterward. The control received background news alone. Volume counts the shares that " *
        raw"investors bought and sold per minute, averaged over the two hours. Extra volume is the volume " *
        raw"with the report minus the control volume, and the increase expresses it as a percentage of " *
        raw"the control volume. Redrawn neighbors were drawn again every second. A rapid repeat is a filled " *
        raw"order that the investor submitted one second after their previous trade. Brackets give 95\% " *
        raw"bootstrap intervals from 20,000 resamples of seeds within network type. Intervals for the " *
        raw"rapid-repeat shares lie within " * bound * raw" percentage points of each estimate.}",
        raw"\label{tab:volume-recovery}",
        raw"\small",
        raw"\setlength{\tabcolsep}{3pt}",
        raw"\begin{tabular*}{\linewidth}{@{\extracolsep{\fill}}llrrrrr@{}}",
        raw"\toprule",
        raw" & & Control & Extra & Increase & \multicolumn{2}{c}{Rapid repeats (\%)}" * ROW_END,
        raw"\cmidrule(l){6-7}",
        raw"Policy & Neighbors & (shares/min) & (shares/min) & (\%) & Control & Report" * ROW_END,
        raw"\midrule",
    ]
    for (i, policy) in enumerate(PLOT_POLICIES)
        if i > 1
            push!(lines, raw"\addlinespace")
        end
        for (observers, label) in (("fixed", "Fixed"), ("sampled", "Redrawn"))
            r = only(eachrow(table[(table.policy .== policy) .& (table.observers .== observers), :]))
            name = observers == "fixed" ? policyname(policy) : ""
            cells = [name, label, number(r.control, 0), withinterval(r.extra, r.extra_low, r.extra_high, 0),
                     withinterval(r.increase, r.increase_low, r.increase_high), number(r.repeats_control),
                     number(r.repeats_report)]
            push!(lines, join(cells, " & ") * ROW_END)
        end
    end
    push!(lines, raw"\bottomrule", raw"\end{tabular*}", raw"\end{table}")
    return join(lines, "\n")
end

"""
    writepreview()

Compile the two tables in the paper's style, so they can be read on a page.
"""
function writepreview()

    document = [raw"\documentclass{article}", raw"\usepackage[preprint]{neurips_2026}", raw"\usepackage{booktabs}",
                raw"\begin{document}", raw"\input{table-forecast-hour}", raw"\input{table-volume-recovery}", raw"\end{document}", ""]
    mktempdir() do scratch
        for name in ("table-forecast-hour.tex", "table-volume-recovery.tex")
            cp(joinpath(TABLE_DIR, name), joinpath(scratch, name))
        end
        write(joinpath(scratch, "tables-preview.tex"), join(document, "\n"))
        log = IOBuffer()
        inputs = "TEXINPUTS" => ".:" * joinpath(PAPER_ROOT, "paper-arxiv") * ":"
        command = addenv(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error tables-preview.tex`; dir=scratch), inputs)
        for _ in 1:2
            if !success(pipeline(command; stdout=log, stderr=log))
                error("pdflatex failed on the tables:\n" * last(String(take!(log)), 2000))
            end
        end
        cp(joinpath(scratch, "tables-preview.pdf"), joinpath(TABLE_DIR, "tables-preview.pdf"); force=true)
    end
    return joinpath(TABLE_DIR, "tables-preview.pdf")
end

if abspath(PROGRAM_FILE) == @__FILE__
    mkpath(TABLE_DIR)
    write(joinpath(TABLE_DIR, "table-forecast-hour.tex"), forecasttable() * "\n")
    write(joinpath(TABLE_DIR, "table-volume-recovery.tex"), volumetable() * "\n")
    println("wrote both tables to ", TABLE_DIR)
    println("wrote ", writepreview())
end
