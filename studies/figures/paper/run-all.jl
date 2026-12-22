# Rebuild every analysis table, figure and LaTeX table of the paper from the saved simulation records.
# From the repository root:
# julia --startup-file=no --project=studies studies/figures/paper/run-all.jl
# Figure 5 needs the SPY minute bars. Set SPY_ONE_MINUTE_FILE to rebuild its data; without the
# variable, the script keeps the Figure 5 tables that are already in figs/data.

# Each script reads files that the scripts before it write.
const SCRIPTS = ("check-replay.jl", "fit-ordinary-forecasts.jl", "mode-uncertainty.jl", "analyze-policy-timing.jl",
                 "analyze-repeat-trades.jl", "recount-outcomes.jl", "analyze-supplement.jl", "figure-data.jl",
                 "stylized-facts.jl", "draw-figures.jl", "write-tables.jl")

"""
    runall()

Run the scripts in order, each in its own Julia process, and stop at the first failure.
"""
function runall()

    root = normpath(joinpath(@__DIR__, "..", "..", ".."))
    for script in SCRIPTS
        if script == "stylized-facts.jl" && !haskey(ENV, "SPY_ONE_MINUTE_FILE")
            println("== stylized-facts.jl skipped: SPY_ONE_MINUTE_FILE is not set")
            continue
        end
        println("== ", script)
        flush(stdout)
        file = joinpath(@__DIR__, script)
        run(Cmd(`$(Base.julia_cmd()) --startup-file=no --project=studies -t 8 $file`; dir=root))
    end
    return nothing
end

runall()
