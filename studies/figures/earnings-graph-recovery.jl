# Compare the same one-hour entry shock and its control across four social graphs.
include(joinpath(@__DIR__, "earnings-news-duration.jl"))

const RECOVERY_GRAPHS = ("grid", "random", "smallworld", "preferential")
const RECOVERY_SEEDS = REFINE_SEEDS
const RECOVERY_OUTPUT = joinpath(DURATION_DIR, "graph-recovery", "julia-$(VERSION)")

"""
    graphrecovery(; two_hours=false)

Repeat the two-exchange earnings experiment on both venues of each graph type.
Start both branches from the same day-two close, apply bad news for one hour,
and follow the pair for three trading sessions from the onset. Save minute-end
transaction prices, cumulative net trader sales, and the shared pre-news hour.
Pass `two_hours=true` to run the longer pulse on the grid with the same controls.
"""
function graphrecovery(; two_hours=false)

    # Fix the original dealer, trader, warmup and entry settings for every graph.
    checkthreads()
    config = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))
    settings = (; (Symbol(k) => v for (k,v) in config["market"])...)
    case = only(c for c in SIZE_CASES if c.name == "2000-shares-per-dealer")
    width = first(CSV.read(joinpath(REFINE_DIR, "ranking.csv"), DataFrame)).width
    stop = 3 * FACTS_MINUTES * 60 # trading seconds across three sessions
    # Keep the second duration on the grid so that the duration comparison changes only the news.
    duration = NEWS_HOUR
    graphs = RECOVERY_GRAPHS
    folder = RECOVERY_OUTPUT
    if two_hours
        duration = 2 * NEWS_HOUR
        graphs = ("grid",)
        folder = joinpath(RECOVERY_OUTPUT, "two-hours")
    end
    news = [panicfeed(FIGURE_WARM + s; duration) for s in 1:duration]
    @assert minimum(news) == -1.0 && last(news) == 0.0
    mixes = [buildentrymix(merge(settings, (; lean=NEWS_BETA * value))) for value in news]
    mkpath(folder)

    # Run each graph and seed independently, saving a completed pair as one file.
    jobs = [(graph, seed) for seed in RECOVERY_SEEDS for graph in graphs]
    Threads.@threads :dynamic for (graph, seed) in jobs

        # Skip only files installed after both branches passed the minute-count checks.
        output = joinpath(folder, "$graph-$seed.csv")
        if !isfile(output)
            pair = size_pair(seed, case, merge(settings, (; kind=graph)), mixes, width;
                checkpoints=(duration, stop), pre_news_seconds=NEWS_HOUR)
            prices = DataFrame(pair.traces)
            prices = prices[rem.(prices.second, 60) .== 0, [:arm, :second, :price, :net_sales]]
            history = DataFrame(pair.history)
            history = history[rem.(history.second, 60) .== 0, :]
            close = only(history.price[history.second .== 0])
            @assert close == only(unique(row.day2_close for row in pair.observations))
            @assert history.second == collect(-NEWS_HOUR:60:0)

            # Require a complete minute grid per branch. Mark pre-news net sales as unmeasured.
            for arm in ("usual", "pulse")
                @assert prices.second[prices.arm .== arm] == collect(60:60:stop)
            end
            pre = DataFrame(arm="shared", second=history.second, price=history.price, net_sales=missing)
            paths = vcat(pre, prices)
            @assert all(p -> isfinite(p) && p > 0, paths.price)
            CSV.write(output * ".tmp", paths)
            mv(output * ".tmp", output)
            println("Completed ", graph, " ", seed)
            flush(stdout)
        end
    end
end

# Run the study only on direct invocation.
if abspath(PROGRAM_FILE) == @__FILE__
    
    # Use the all-graph one-hour study by default, or the grid-only duration comparison.
    if !(isempty(ARGS) || ARGS == ["two-hours"])
        throw(ArgumentError("use no argument or two-hours"))
    end
    graphrecovery(; two_hours=!isempty(ARGS))
end
