# Recount the market outcomes from the executed prices with separate code, and compare them with
# market-endpoints.csv and estimates.csv. Run analyze-policy-timing.jl first.
# Writes independent-check.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))

const RECOUNT_SEED = 151218  # differs from the seed of the main analysis

"""
    confirmation(gaps, start, run) -> (minutes, unconfirmed)

Count closes one at a time until `run` closes in a row lie at or above half the starting gap.
Pairs that did not start below their control get `NaN` for both.
"""
function confirmation(gaps::Vector{Float64}, start::Real, run::Integer)

    if start >= 0
        return NaN, NaN
    end
    streak = 0
    for (minute, gap) in enumerate(gaps)
        if gap >= start / 2
            streak += 1
        else
            streak = 0
        end
        if streak == run
            return Float64(minute), 0.0
        end
    end
    return 120.0, 1.0
end

"""
    pairedgaps(path) -> Dict

Read one market and return its paired price gaps as `gaps[(phase, policy, observers)]`, on a scale
where the prior close is 100.
"""
function pairedgaps(path::AbstractString)

    record = Dict{Tuple{String,String,String,String,Int},Float64}()
    for r in eachrow(readtable(path))
        record[(r.phase, r.policy, r.observers, r.arm, r.minute)] = 100 * (r.price / r.prior_close)
    end
    @assert length(record) == 2160
    gaps = Dict{Tuple{String,String,String},Vector{Float64}}()
    for (phase, minutes) in (("report", 1:60), ("recovery", 61:180))
        for policy in PLOT_POLICIES
            for observers in OBSERVERS
                path_gap = Float64[]
                for t in minutes
                    report = record[(phase, policy, observers, "background_earnings", t)]
                    control = record[(phase, policy, observers, "background", t)]
                    push!(path_gap, report - control)
                end
                gaps[(phase, policy, observers)] = path_gap
            end
        end
    end
    return gaps
end

"""
    recount(markets) -> DataFrame

One row per market, policy and neighbor arrangement, checked against market-endpoints.csv.
"""
function recount(markets::DataFrame)

    saved = readtable(joinpath(ANALYSIS_DIR, "market-endpoints.csv"))
    lookup = Dict((r.seed, r.phase, r.policy, r.observers) => r for r in eachrow(saved))
    results = DataFrame()
    for market in eachrow(markets)
        gaps = pairedgaps(joinpath(STUDY_DIR, "experiment", "wait-1", "$(market.graph)-$(market.seed).csv.gz"))
        start = gaps[("report", "reference", "fixed")][end]
        for policy in PLOT_POLICIES
            for observers in OBSERVERS
                d = gaps[("report", policy, observers)]
                g = gaps[("recovery", policy, observers)]
                wait, missed = confirmation(g, start, 5)

                # Compare with the main analysis, treating two NaN values as equal.
                during = lookup[(market.seed, "report", policy, observers)]
                after = lookup[(market.seed, "recovery", policy, observers)]
                counted = [minimum(d), d[end], g[60], g[end], wait, missed]
                expected = [during.worst_gap, during.gap_end, after.gap_60, after.gap_end, after.waiting_minutes, after.unconfirmed]
                @assert isapprox(counted, expected; atol=1e-9, nans=true) "market $(market.seed) differs"
                push!(results, (; seed=market.seed, graph=market.graph, policy, observers, worst=minimum(d), var"end"=d[end],
                                first_worst_minute=argmin(d), half1=confirmation(g, start, 1)[1], half5=wait,
                                half10=confirmation(g, start, 10)[1], unconfirmed=missed, gap60=g[60], gap120=g[end]))
            end
        end
    end
    return results
end

"""
    checkprimary(results)

Recompute the two primary paired differences, and check their intervals with separate resampling.
"""
function checkprimary(results::DataFrame)

    estimates = readtable(joinpath(ANALYSIS_DIR, "estimates.csv"))
    fixed = results[results.observers .== "fixed", :]
    for (field, first_policy, second_policy, metric) in (("end", "reference", "neutral", "gap_end"),
                                                         ("half5", "reverse", "neutral", "waiting_minutes"))
        a = fixed[fixed.policy .== first_policy, :]
        b = fixed[fixed.policy .== second_policy, :]
        @assert a.seed == b.seed
        delta = a[!, field] .- b[!, field]
        row = only(eachrow(estimates[estimates.primary .& (estimates.metric .== metric), :]))
        @assert isapprox(nanmean(delta), row.mean) && count(isfinite, delta) == row.n

        # The network type cycles every four seeds, so each stratum is every fourth market.
        rng = Xoshiro(RECOUNT_SEED)
        means = zeros(BOOTSTRAP_DRAWS)
        for draw in 1:BOOTSTRAP_DRAWS
            sample = Float64[]
            for stratum in 1:4
                append!(sample, rand(rng, delta[stratum:4:end], 50))
            end
            means[draw] = nanmean(sample)
        end
        low, high = quantile(means, [0.0125, 0.9875])
        @assert abs(low - row.lower) < 0.7 && abs(high - row.upper) < 0.7
        println(metric, ", ", row.policy, ": ", @sprintf("%.2f [%.2f, %.2f]", nanmean(delta), low, high),
                @sprintf("  main analysis [%.2f, %.2f]", row.lower, row.upper))
    end
    return nothing
end

results = recount(studymarkets(readprotocol()))
checkprimary(results)
writetable(joinpath(ANALYSIS_DIR, "independent-check.csv"), results)
println("Recounted ", nrow(results), " outcomes from 432,000 minute records.")
