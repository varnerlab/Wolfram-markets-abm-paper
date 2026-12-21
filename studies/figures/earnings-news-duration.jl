# Compare one- and two-hour announcements with the same small dealer inventories and market histories.
include(joinpath(@__DIR__, "earnings-order-size.jl"))

const DURATION_DIR = joinpath(SIZE_DIR, "news-duration")
const NEWS_HOUR = 3600 # one simulated second per update
const DURATION_CHECKS = (400, 1800, NEWS_HOUR, 5400, 2 * NEWS_HOUR, 3 * NEWS_HOUR, 4 * NEWS_HOUR)

"""
    durationstudy(; good_news=false)

Compare one and two trading hours of earnings news in the 40 day-three markets with
2,000 total starting shares per dealer. Follow each pair until four hours after the open.

### Arguments
Set `good_news=true` to reverse the news signal at every second with the same seeds and dealer rules.

### Returns
Writes the final trading hour of day two, the day-three prices at ten-second intervals,
event checkpoints and input news schedules in `news-duration/`, or its `good-news/` subdirectory.

### Example
Run `julia --project=studies -t 8 studies/figures/earnings-news-duration.jl`.

### Throws
An assertion fails if the peak or neutral endpoint changes, or if ordinary-news prices or net sales
differ from the original experiment at any shared observation.
"""
function durationstudy(; good_news=false)

    # Select the archived market settings and the experiment's literal dealer share budget.
    checkthreads()
    output = DURATION_DIR
    if good_news
        output = joinpath(DURATION_DIR, "good-news")
    end
    mkpath(output)
    config = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))
    settings = (; (Symbol(k) => v for (k, v) in config["market"])...)
    case = only(c for c in SIZE_CASES if c.name == "2000-shares-per-dealer")
    @assert case.total_shares_per_dealer == 2000 && case.lot == 1
    width = first(CSV.read(joinpath(REFINE_DIR, "ranking.csv"), DataFrame)).width
    seeds = collect(REFINE_SEEDS)

    # Retain the original short-pulse controls for exact validation on the overlapping clock.
    original = CSV.read(joinpath(SIZE_DIR, case.name * "-paths.csv"), DataFrame)
    columns = [:seed, :second, :price, :net_sales, :day2_close]
    original_control = sort(original[original.arm .== "usual", columns], [:seed, :second])
    original_end = maximum(original_control.second)
    matched_control = DataFrame()
    for duration in (NEWS_HOUR, 2 * NEWS_HOUR)

        # Stretch the historical feed in time while preserving its original amplitude and symmetry.
        feed = [panicfeed(FIGURE_WARM + second; duration) for second in 0:duration]
        @assert feed[1] == feed[end] == settings.lean == 0.0
        @assert feed[div(duration, 2) + 1] == -1.0 # first element is the day-two close
        @assert all(x -> -1 <= x < 0, feed[2:end-1])

        # A positive earnings surprise has the opposite sign and the same strength at every second.
        if good_news
            feed = -feed
        end
        mixes = [buildentrymix(merge(settings, (; lean=NEWS_BETA * value))) for value in feed[2:end]]
        CSV.write(joinpath(output, "feed-$duration.csv"), DataFrame(second=0:duration, news=feed))

        # Fork every seed before the news, then run the control and earnings branches.
        runs = Vector{NamedTuple}(undef, length(seeds))
        Threads.@threads :dynamic for i in eachindex(seeds)
            runs[i] = size_pair(seeds[i], case, settings, mixes, width;
                checkpoints=DURATION_CHECKS, pre_news_seconds=NEWS_HOUR)
        end
        prices = DataFrame(reduce(vcat, [r.traces for r in runs]))
        endpoints = DataFrame(reduce(vcat, [r.observations for r in runs]))

        # Check prices, prior closes and net sales against the old controls and across durations.
        control = sort(prices[prices.arm .== "usual", columns], [:seed, :second])
        @assert control[control.second .<= original_end, :] == original_control
        if !isempty(matched_control)
            @assert matched_control == control
        end
        matched_control = control

        # Both pulse durations must share the same pre-news prices through the day-two close.
        history = DataFrame(reduce(vcat, [r.history for r in runs]))
        before = joinpath(output, "prices-before-news.csv")
        if duration == NEWS_HOUR
            CSV.write(before, history)
        else
            @assert history == CSV.read(before, DataFrame)
        end

        # Store day-three observations separately so the event statistics use the original window.
        CSV.write(joinpath(output, "prices-$duration.csv"), prices)
        CSV.write(joinpath(output, "checkpoints-$duration.csv"), endpoints)
        println("Verified all 40 pairs for ", duration, " seconds of news.")
        flush(stdout)
    end
end

# Run both durations when the study is invoked as a script.
if abspath(PROGRAM_FILE) == @__FILE__

    # An optional good-news argument selects the mirror experiment.
    if !(isempty(ARGS) || ARGS == ["good-news"])
        throw(ArgumentError("use no argument for bad news or good-news for the mirror experiment"))
    end
    durationstudy(; good_news=!isempty(ARGS))
end
