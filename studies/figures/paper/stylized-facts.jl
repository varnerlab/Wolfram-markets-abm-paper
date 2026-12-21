# Compare growth and volume in ordinary stay-or-reverse markets with matched windows of SPY, the
# exchange-traded fund that tracks the S&P 500, and build the source tables of Figure 5.
# Needs the SPY minute bars: set SPY_ONE_MINUTE_FILE to the JLD2 file before running. The bars stay
# outside the repository; only the summaries below are saved.
# Run with several threads to speed up the shuffles: julia -t 8 --startup-file=no --project=studies ...
# Writes figs/data/Fig5-stylized-facts.csv, Fig5-null-bands.csv and Fig5-volume-histogram.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "GrowthFacts.jl"))
using JLD2
using Dates

const LAGS = 1:50
const RELATIVE_SIZE = range(0, 5; length=501)  # growth magnitude in units of the sample's SD
const SPY_DAYS = 141
const WINDOW_DAYS = 6
const SHUFFLES = 1000
const SHUFFLE_SEED = 20261220
const HISTOGRAM_EDGES = range(-2.5, 1.0; step=0.1)  # log10 of volume relative to the sample mean

"""
    modelsamples() -> Vector{Tuple{Matrix,Matrix}}

Growth rates and volumes of the 80 six-session training markets under stay or reverse, one row per
session. Each sample's statistics are checked against the saved growth facts.
"""
function modelsamples()

    saved = readtable(joinpath(ANALYSIS_DIR, "growth-reference.csv"))
    @assert nrow(saved) == 80 && allunique(saved.seed)
    samples = Tuple{Matrix{Float64},Matrix{Float64}}[]
    for record in eachrow(saved)
        df = readtable(joinpath(STUDY_DIR, "training", "reference", "$(record.graph)-$(record.seed).csv.gz"))
        @assert df.minute == 1:2340
        prices = permutedims(reshape(Float64.(df.price), MINUTES_PER_SESSION, 6))
        volume = permutedims(reshape(Float64.(df.purchases .+ df.sales), MINUTES_PER_SESSION, 6))[:, 2:end]
        g = annualgrowth(prices)
        for (name, value) in measurefacts(g, volume)
            @assert isapprox(value, record[name]; atol=1e-10)
        end
        push!(samples, (g, volume))
    end
    return samples
end

"""
    spysessions() -> (growth, volume)

One-minute growth rates per trading year and volumes of the 141 complete SPY sessions from
27 April to 13 November 2026, one row per session and 389 columns. Changes between sessions are excluded.
"""
function spysessions()

    # Read the original dataset, or a CSV with New York minute starts such as 2026-04-27T09:30:00.
    path = ENV["SPY_ONE_MINUTE_FILE"]
    if endswith(path, ".jld2")
        bars = JLD2.load(path, "dataset")
    else
        bars = CSV.read(path, DataFrame; types=Dict(:timestamp => DateTime, :close => Float64, :volume => Float64))
    end
    keep = Date(2026, 4, 27) .<= Date.(bars.timestamp) .<= Date(2026, 11, 13)
    stamps = bars.timestamp[keep]
    closes = Float64.(bars.close[keep])
    shares = Float64.(bars.volume[keep])
    @assert issorted(stamps) && length(stamps) == SPY_DAYS * 390
    @assert all(x -> isfinite(x) && x > 0, closes) && all(x -> isfinite(x) && x >= 0, shares)

    growth = zeros(SPY_DAYS, 389)
    volume = zeros(SPY_DAYS, 389)
    for day in 1:SPY_DAYS

        # Confirm 390 consecutive New York minute bars before taking differences within the session.
        session = ((day - 1) * 390 + 1):(day * 390)
        @assert Time(stamps[first(session)]) == Time(9, 30) && Time(stamps[last(session)]) == Time(15, 59)
        @assert all(==(Minute(1)), diff(stamps[session]))

        # Match the growth between two closes to the volume in the later minute.
        p = closes[session]
        growth[day, :] = log.(p[2:end] ./ p[1:end-1]) .* (252 * 390)
        volume[day, :] = shares[session][2:end]
    end
    return growth, volume
end

"""
    spysamples(growth, volume) -> Vector{Tuple{Matrix,Matrix}}

The 136 overlapping six-session windows of SPY.
"""
function spysamples(growth::Matrix{Float64}, volume::Matrix{Float64})

    samples = Tuple{Matrix{Float64},Matrix{Float64}}[]
    for first_day in 1:(SPY_DAYS - WINDOW_DAYS + 1)
        days = first_day:(first_day + WINDOW_DAYS - 1)
        push!(samples, (growth[days, :], volume[days, :]))
    end
    @assert length(samples) == 136
    return samples
end

"""
    checkspy(samples)

Fail unless the SPY windows reproduce the study's saved benchmark percentiles and correlations.
"""
function checkspy(samples)

    measured = [Dict(measurefacts(g, v)) for (g, v) in samples]
    benchmark = readtable(joinpath(STUDY_DIR, "spy-benchmark.csv"))
    for row in eachrow(benchmark)
        values = [m[row.metric] for m in measured]
        @assert isapprox([quantile(values, 0.1), quantile(values, 0.5), quantile(values, 0.9)],
                         [row.p10, row.median, row.p90]; atol=1e-10)
    end
    saved = readtable(joinpath(RESULTS_DIR, "news-readers", "volume-facts.csv"))
    saved = sort(saved[(saved.market .== "SPY") .& (saved.scale .== "raw"), :], :window)
    @assert isapprox([m["volume_abs_growth"] for m in measured], saved.volume_abs_growth; atol=1e-10)
    return nothing
end

"""
    acfcurve(x) -> Vector{Float64}

The within-session autocorrelation of `x` (sessions × minutes) at lags 1 to 50, centered on the
pooled mean and divided by the pooled variance, as in `withinacf`.
"""
function acfcurve(x::AbstractMatrix)

    # Store each session as a contiguous column of centered values.
    centered = permutedims(x .- mean(x))
    variance = sum(abs2, centered) / length(centered)
    minutes, sessions = size(centered)
    curve = zeros(length(LAGS))
    for (j, lag) in enumerate(LAGS)
        total = 0.0
        for s in 1:sessions
            for t in 1:(minutes - lag)
                total += centered[t, s] * centered[t+lag, s]
            end
        end
        curve[j] = total / (sessions * (minutes - lag)) / variance
    end
    return curve
end

"""
    mediancurves(samples) -> (signed, magnitude, volume)

The median autocorrelation across samples at each lag, for signed growth, absolute growth and volume.
"""
function mediancurves(samples)

    n = length(samples)
    curves = [zeros(n, length(LAGS)) for _ in 1:3]
    Threads.@threads for i in 1:n
        g, v = samples[i]
        curves[1][i, :] = acfcurve(g)
        curves[2][i, :] = acfcurve(abs.(g))
        curves[3][i, :] = acfcurve(v)
    end
    return [vec(median(c; dims=1)) for c in curves]
end

"""
    shufflesessions(rng, g, v) -> (g, v)

Shuffle the minutes within each session, moving each minute's growth and volume together.
"""
function shufflesessions(rng::AbstractRNG, g::Matrix{Float64}, v::Matrix{Float64})

    gs = similar(g)
    vs = similar(v)
    for s in 1:size(g, 1)
        order = randperm(rng, size(g, 2))
        gs[s, :] = g[s, order]
        vs[s, :] = v[s, order]
    end
    return gs, vs
end

"""
    nullbands(model, spy_growth, spy_volume) -> DataFrame

The 2.5th and 97.5th percentiles of each plotted median curve when the minutes are shuffled within
every session, over 1,000 shuffles. SPY days are shuffled before the windows are formed.
"""
function nullbands(model, spy_growth::Matrix{Float64}, spy_volume::Matrix{Float64})

    rng = Xoshiro(SHUFFLE_SEED)
    draws = Dict(name => [zeros(SHUFFLES, length(LAGS)) for _ in 1:3] for name in ("Model", "SPY"))
    for r in 1:SHUFFLES
        shuffled = [shufflesessions(rng, g, v) for (g, v) in model]
        gs, vs = shufflesessions(rng, spy_growth, spy_volume)
        for (name, samples) in (("Model", shuffled), ("SPY", spysamples(gs, vs)))
            curves = mediancurves(samples)
            for k in 1:3
                draws[name][k][r, :] = curves[k]
            end
        end
    end

    bands = DataFrame()
    for (k, letter) in enumerate(("b", "c", "e"))
        frame = DataFrame(panel=letter, x=collect(LAGS))
        for name in ("Model", "SPY")
            d = draws[name][k]
            frame[!, name*"_low"] = [quantile(d[:, j], 0.025) for j in 1:length(LAGS)]
            frame[!, name*"_high"] = [quantile(d[:, j], 0.975) for j in 1:length(LAGS)]
        end
        append!(bands, frame)
    end
    return bands
end

"""
    summarize(samples) -> (below, correlation)

For each sample: the share of minutes at or below each relative growth size, and the same-minute
correlation of volume with absolute growth.
"""
function summarize(samples)

    n = length(samples)
    below = zeros(n, length(RELATIVE_SIZE))
    correlation = zeros(n)
    for (i, (g, v)) in enumerate(samples)
        sd = std(g; corrected=false)
        @assert sd > 0 && mean(v) > 0
        sorted = sort(vec(abs.(g) ./ sd))
        below[i, :] = [100 * searchsortedlast(sorted, x) / length(sorted) for x in RELATIVE_SIZE]
        correlation[i] = cor(vec(v), vec(abs.(g)))
    end
    return below, correlation
end

"""
    volumehistogram(samples) -> (shares, zero_share)

Each sample's share of minutes in each tenth of a decade of volume relative to the sample mean,
averaged over samples, and the mean share of minutes with no trades, which a log scale cannot show.
"""
function volumehistogram(samples)

    nbins = length(HISTOGRAM_EDGES) - 1
    shares = zeros(nbins)
    zero_share = 0.0
    for (_, v) in samples
        scaled = vec(v ./ mean(v))
        zero_share += 100 * mean(scaled .== 0) / length(samples)
        for x in scaled
            if x == 0
                continue
            end
            position = log10(x)
            # Bins include their left edge; the last bin also includes its right edge.
            if HISTOGRAM_EDGES[1] <= position < HISTOGRAM_EDGES[end]
                k = searchsortedlast(HISTOGRAM_EDGES, position)
                shares[k] += 100 / length(scaled) / length(samples)
            elseif position == HISTOGRAM_EDGES[end]
                shares[end] += 100 / length(scaled) / length(samples)
            end
        end
    end
    return shares, zero_share
end

"""
    run()

Summarize both sets of samples and write the Figure 5 source tables.
"""
function run()

    model = modelsamples()
    spy_growth, spy_volume = spysessions()
    spy = spysamples(spy_growth, spy_volume)
    checkspy(spy)

    # Medians across samples at each size or lag; panel f gives the 10th, 50th and 90th percentiles.
    facts = DataFrame()
    summaries = Dict(name => summarize(samples) for (name, samples) in (("Model", model), ("SPY", spy)))
    curves = Dict(name => mediancurves(samples) for (name, samples) in (("Model", model), ("SPY", spy)))
    append!(facts, DataFrame(panel="a", x=collect(RELATIVE_SIZE), Model=vec(median(summaries["Model"][1]; dims=1)),
                             SPY=vec(median(summaries["SPY"][1]; dims=1))))
    for (k, letter) in enumerate(("b", "c", "e"))
        append!(facts, DataFrame(panel=letter, x=collect(LAGS), Model=curves["Model"][k], SPY=curves["SPY"][k]))
    end
    append!(facts, DataFrame(panel="f", x=[0.1, 0.5, 0.9], Model=quantile(summaries["Model"][2], [0.1, 0.5, 0.9]),
                             SPY=quantile(summaries["SPY"][2], [0.1, 0.5, 0.9])))
    writetable(joinpath(FIGURE_DATA_DIR, "Fig5-stylized-facts.csv"), facts)

    # Share of minutes per bin of volume relative to the sample mean.
    histogram = DataFrame()
    for (name, samples) in (("Model", model), ("SPY", spy))
        shares, zero_share = volumehistogram(samples)
        append!(histogram, DataFrame(series=name, left=HISTOGRAM_EDGES[1:end-1], right=HISTOGRAM_EDGES[2:end], share=shares))
        @printf("%-5s zero-volume minutes %.2f%%\n", name, zero_share)
    end
    writetable(joinpath(FIGURE_DATA_DIR, "Fig5-volume-histogram.csv"), histogram)

    bands = nullbands(model, spy_growth, spy_volume)
    writetable(joinpath(FIGURE_DATA_DIR, "Fig5-null-bands.csv"), bands)
    println("Wrote the Figure 5 source tables to ", FIGURE_DATA_DIR)
    return nothing
end

run()
