# Run with julia --project=studies studies/figures/garch-calibration.jl and a command:
# targets train, screen, train <depth index> <rank> <seed>, select,
# validate <depth index> <seed>, validate-baseline <depth index> <seed>, targets validation, or report.
include(joinpath(@__DIR__, "garch-news.jl"))
using FileWatching.Pidfile: mkpidlock

const FIT_SCALES = ((22.5, 0.09), (35.0, 0.12))
const CHECK_SEEDS = (101, 203, 307)
const FIT_FIELDS = (:vol1, :abs1, :abs10, :abs50, :tail3, :tail5)
const FIT_BASELINE = (; ORIGINAL_GARCH..., half_minutes=30)

"""
    dynamics(df, alpha, half_minutes)

Set the long-run variance to one and convert the expected variance half-life to seconds.

### Arguments
- `df` is the integer Student-t degrees of freedom, and `alpha` is the shock weight.
- `half_minutes` is the variance half-life in trading minutes.

### Returns
A named tuple of GARCH parameters.

### Example
`dynamics(6, 0.009, 30)`

### Throws
An assertion fails for inadmissible parameters.
"""
function dynamics(df, alpha, half_minutes)
    persistence = 0.5^(1 / (60 * half_minutes))
    @assert df > 2 && isfinite(half_minutes) && half_minutes > 0 && 0 <= alpha <= persistence < 1
    return (; df, alpha, half_minutes, beta=persistence-alpha, omega=1-persistence)
end

"""
    fitmoments(days)

Measure within-day growth-rate volatility, clustering, tail frequencies, and signed dependence.

### Arguments
- `days` contains one vector of one-minute growth rates per session.

### Returns
Volatility and tail frequencies in percent and autocorrelations in dimensionless units.

### Example
`fitmoments([randn(Xoshiro(11), 389)])`

### Throws
The sample must contain growth rates.
"""
function fitmoments(days)
    return (; vol1=100*volatility(days), abs1=pooledautocorrelation(days, 1; absolute=true),
        abs10=pooledautocorrelation(days, 10; absolute=true), abs50=pooledautocorrelation(days, 50; absolute=true),
        tail3=100*tailshare(days, 3.0), tail5=100*tailshare(days, 5.0),
        vol10=100*volatility(blockdays(days, 10)), signed1=pooledautocorrelation(days, 1))
end

"""
    spytargets(split)

Split the SPY dates chronologically at 70 percent and save aggregate statistics for one period.
Also measure the variation of each statistic across consecutive six-session windows, the duration of one simulation.

### Arguments
- `split` is "train" or "validation". The raw input is read in place through SPY_ONE_MINUTE_FILE.

### Returns
Nothing. The output contains period summaries and dates.

### Example
`spytargets("train")`

### Throws
An assertion fails for unordered or nonconsecutive within-day bars.
"""
function spytargets(split)
    @assert split in ("train", "validation")
    prices = JLD2.load(ENV["SPY_ONE_MINUTE_FILE"], "dataset")
    stamps = prices.timestamp
    dates = Date.(stamps)
    @assert issorted(stamps) && all(isfinite, prices.close) && all(>(0), prices.close)
    for k in 2:length(stamps)
        if dates[k] == dates[k-1]
            @assert stamps[k] - stamps[k-1] == Minute(1)
        end
    end
    dates = unique(dates)
    days = daygrowthrates(stamps, prices.close)
    cut = fld(7*length(dates),10)
    indices = 1:cut
    if split == "validation"
        indices = (cut+1):length(dates)
    end
    sample = days[indices]
    target = fitmoments(sample)
    info = (; first_date=first(dates[indices]), last_date=last(dates[indices]), sessions=length(sample), n=sum(length,sample))
    mkpath(GARCH_FIT_FOLDER)
    CSV.write(joinpath(GARCH_FIT_FOLDER, "spy-$split.csv"), DataFrame([(; info..., target...)]))
    windows = DataFrame([fitmoments(sample[i:i+FACTS_SESSIONS-1]) for i in 1:(length(sample)-FACTS_SESSIONS+1)])
    summaries = DataFrame(statistic=String[], median=Float64[], p10=Float64[], p90=Float64[])
    for field in names(windows)
        lo, mid, hi = quantile(windows[!,field], [0.1,0.5,0.9])
        push!(summaries, (field,mid,lo,hi))
    end
    CSV.write(joinpath(GARCH_FIT_FOLDER, "spy-$split-six-sessions.csv"), summaries)
    if split == "train"
        deviations = combine(windows, names(windows) .=> std; renamecols=false)
        CSV.write(joinpath(GARCH_FIT_FOLDER, "training-window-sd.csv"), deviations)
    end
    return nothing
end

"""
    momentloss(moments, target, spread)

Score volatility, clustering, and extremes with equal weight for each of the three groups.

### Arguments
- `moments` and `target` contain simulated and training-period statistics.
- `spread` contains the standard deviations across six-session SPY windows in training.

### Returns
The mean of the three groups' mean squared standardized errors.

### Example
`momentloss(target, target, spread)` gives zero.

### Throws
An assertion fails if an empirical weight has a zero or nonfinite denominator.
"""
function momentloss(moments, target, spread)
    errors = Float64[]
    for field in FIT_FIELDS
        @assert isfinite(spread[field]) && spread[field] > 0
        push!(errors, ((moments[field]-target[field])/spread[field])^2)
    end
    return (errors[1] + mean(errors[2:4]) + mean(errors[5:6])) / 3
end

"""
    baselinefolder(depth, sigma, seed)

### Arguments
- `depth`, `sigma`, and `seed` identify an archived weak-news run.

### Returns
The folder containing the minute closes.

### Example
`baselinefolder(35.0, 0.12, 11)`

### Throws
None.
"""
function baselinefolder(depth, sigma, seed)
    return joinpath(@__DIR__, "results", "scale-calibration",
        "continuous-weight-0.01-depth-$depth-vol-$sigma-market-$seed-news-$seed")
end

"""
    fitbars(depth, sigma, spec, seed)

Read the minute closes of a market, reusing the original calibration runs when available.

### Arguments
- `depth`, `sigma`, `spec`, and `seed` identify the dealer depth, shock size, dynamics, and replicate.

### Returns
A data frame of simulated minute closes and shocks.

### Example
`fitbars(35.0, 0.12, FIT_BASELINE, 11)`

### Throws
A missing or incomplete run fails the read or the time index check.
"""
function fitbars(depth, sigma, spec, seed)
    folder = garchfitfolder("continuous", 0.01, depth, sigma, spec, seed, seed)
    if seed in FIGURE_SEEDS && spec.df==FIT_BASELINE.df && spec.alpha==FIT_BASELINE.alpha && spec.half_minutes==30
        folder = baselinefolder(depth, sigma, seed)
    end
    bars = CSV.read(joinpath(folder, "minutes.csv"), DataFrame)
    @assert bars.elapsed == 60:60:(FACTS_SESSIONS*SESSION_SECONDS)
    @assert bars.day == cld.(bars.elapsed, SESSION_SECONDS) && all(isfinite,bars.price) && all(>(0),bars.price)
    return bars
end

"""
    fitmarket(depth, sigma, spec, seed)

Run one calibration market, reusing the archived bars when the same job has already finished.

### Arguments
- `depth`, `sigma`, `spec`, and `seed` identify the dealer inventory, shock size, dynamics, and seed.

### Returns
Nothing. The completed minute series is checked before the run lock is released.

### Example
`fitmarket(35.0, 0.12, FIT_BASELINE, 101)`

### Throws
An incomplete or invalid minute series fails the time index check.
"""
function fitmarket(depth, sigma, spec, seed)
    folder = garchfitfolder("continuous", 0.01, depth, sigma, spec, seed, seed)
    mkpath(folder)
    lock = mkpidlock(joinpath(folder,"market.pid"); stale_age=3600)
    try
        if !isfile(joinpath(folder,"minutes.csv"))
            garchmarket("continuous", seed; news_weight=0.01, dealer_depth=depth,
                annual_dealer_volatility=sigma, dynamics=spec)
        end
        fitbars(depth, sigma, spec, seed)
    finally
        close(lock)
    end
    return nothing
end

"""
    unitshocks(seed, spec)

Replay one dealer stream at unit per-second scale, including the variance prehistory.

### Arguments
- `seed` is the market seed and `spec` sets the Student-t GARCH dynamics.

### Returns
The sum of standardized dealer shocks in every minute.

### Example
`unitshocks(11, FIT_BASELINE)`

### Throws
Invalid GARCH coefficients can give a square-root error.
"""
function unitshocks(seed, spec)
    normal = Xoshiro(10_000 + seed)
    past = Xoshiro(60_000 + seed)
    denominator = Xoshiro(50_000 + seed)
    for t in 1:FACTS_PREFIX
        randn(normal)
    end
    h = 1.0
    for t in 1:(8*3600)
        _, h = dealershock(randn(past), denominator, h, spec)
    end
    shock = zeros(FACTS_SESSIONS*FACTS_MINUTES)
    for minute in eachindex(shock)
        for second in 1:60
            draw, h = dealershock(randn(normal), denominator, h, spec)
            shock[minute] += draw
        end
    end
    return shock
end

"""
    screenfit()

Hold the archived trading contribution fixed while replacing dealer shocks to screen parameters.
Check the baseline reconstruction and retain two candidates per depth for full market simulation.

### Arguments
None.

### Returns
Nothing. Writes the scores and shortlist using training dates and seeds only.

### Example
`screenfit()`

### Throws
An assertion fails if the standard dealer stream differs from the archived baseline.
"""
function screenfit()
    target = first(CSV.read(joinpath(GARCH_FIT_FOLDER, "spy-train.csv"), DataFrame))
    spread = first(CSV.read(joinpath(GARCH_FIT_FOLDER, "training-window-sd.csv"), DataFrame))
    residuals = Dict{Tuple{Float64,Int}, Matrix{Float64}}()
    for seed in FIGURE_SEEDS, (depth, sigma) in FIT_SCALES
        bars = fitbars(depth, sigma, FIT_BASELINE, seed)
        scale = sigma / sqrt(252*390*60)
        @assert unitshocks(seed, FIT_BASELINE) .* scale ≈ bars.dealer_shock
        closes = reshape(bars.price, FACTS_MINUTES, :)
        shocks = reshape(bars.dealer_shock, FACTS_MINUTES, :)
        residuals[depth,seed] = log.(closes[2:end,:] ./ closes[1:end-1,:]) .- shocks[2:end,:]
    end
    rows = NamedTuple[]
    for df in (3,4,6,10), half_minutes in (10,30,90,180), alpha in (0.006,0.009,0.015,0.025,0.04,0.065)
        spec = dynamics(df, alpha, half_minutes)
        scores = zeros(length(FIT_SCALES))
        for seed in FIGURE_SEEDS
            tape = reshape(unitshocks(seed, spec), FACTS_MINUTES, :)
            for (i,(depth,sigma)) in enumerate(FIT_SCALES)
                rates = residuals[depth,seed] .+ (sigma/sqrt(252*390*60)) .* tape[2:end,:]
                moments = fitmoments([collect(day) for day in eachcol(rates)])
                scores[i] += momentloss(moments, target, spread) / length(FIGURE_SEEDS)
            end
        end
        for (i,(depth,sigma)) in enumerate(FIT_SCALES)
            push!(rows,(; depth,sigma,df,half_minutes,alpha,loss=scores[i]))
        end
    end
    scores = sort(DataFrame(rows), [:depth,:loss])
    shortlist = DataFrame()
    for (depth,sigma) in FIT_SCALES
        candidates = first(scores[scores.depth .== depth,:],2)
        candidates.rank = 1:2
        append!(shortlist,candidates)
    end
    CSV.write(joinpath(GARCH_FIT_FOLDER, "screen.csv"), scores)
    CSV.write(joinpath(GARCH_FIT_FOLDER, "shortlist.csv"), shortlist)
    return nothing
end

"""
    finalist(depth, rank)

### Arguments
- `depth` selects a dealer inventory. Rank zero selects the baseline and positive ranks select the screened candidates.

### Returns
The GARCH parameters for the requested candidate.

### Example
`finalist(35.0, 1)`

### Throws
A missing shortlist or unknown rank fails the lookup.
"""
function finalist(depth, rank)
    if rank == 0
        return FIT_BASELINE
    end
    shortlist = CSV.read(joinpath(GARCH_FIT_FOLDER, "shortlist.csv"), DataFrame)
    row = only(eachrow(shortlist[(shortlist.depth .== depth) .& (shortlist.rank .== rank), :]))
    return dynamics(row.df, row.alpha, row.half_minutes)
end

"""
    assessfit(split)

Score full price paths at both depths using within-day one-minute and ten-minute growth rates.
For training, choose among the original dealer and the two screened candidates at each depth.

### Arguments
- `split` is "train" for candidate selection or "validation" for locked settings and fresh seeds.

### Returns
Nothing. Writes per-seed and mean statistics, and writes the two training choices before validation.

### Example
`assessfit("train")`

### Throws
Missing markets, incompatible times, or different paired news and Gaussian shocks fail verification.
"""
function assessfit(split)
    @assert split in ("train","validation")
    target = first(CSV.read(joinpath(GARCH_FIT_FOLDER,"spy-$split.csv"),DataFrame))
    spread = first(CSV.read(joinpath(GARCH_FIT_FOLDER,"training-window-sd.csv"),DataFrame))
    choices = DataFrame()
    seeds = collect(FIGURE_SEEDS)
    if split == "validation"
        choices = CSV.read(joinpath(GARCH_FIT_FOLDER,"choices.csv"),DataFrame)
        seeds = collect(CHECK_SEEDS)
    end
    rows = NamedTuple[]
    components = NamedTuple[]
    for (depth,sigma) in FIT_SCALES
        ranks = [0,1,2]
        if split == "validation"
            rank = only(choices.rank[choices.depth .== depth])
            ranks = unique([0,rank])
        end
        for seed in seeds
            baseline = fitbars(depth,sigma,FIT_BASELINE,seed)
            for rank in ranks
                spec = finalist(depth,rank)
                bars = fitbars(depth,sigma,spec,seed)
                @assert bars.news_sum == baseline.news_sum && bars.gaussian_shock == baseline.gaussian_shock
                @assert bars.dealer_shock ≈ unitshocks(seed,spec) .* (sigma/sqrt(252*390*60))
                days = [growthrates(collect(close)) for close in eachcol(reshape(bars.price,FACTS_MINUTES,:))]
                m = fitmoments(days)
                push!(rows,(; depth, sigma, rank, df=spec.df, alpha=spec.alpha, half_minutes=spec.half_minutes,
                    seed, sessions=length(days), n=sum(length,days), m..., loss=momentloss(m,target,spread)))
                # Subtract the realized dealer shock from each within-session growth rate.
                # The remainder includes the order flow induced by that same shock.
                shocks = [collect(day[2:end]) for day in eachcol(reshape(bars.dealer_shock,FACTS_MINUTES,:))]
                trading = [days[d] .- shocks[d] for d in eachindex(days)]
                for (component, series) in (("dealer shock",shocks),("trading contribution",trading))
                    push!(components,(; depth,sigma,rank,seed,component,fitmoments(series)...))
                end
            end
        end
    end
    runs = DataFrame(rows)
    keys = [:depth,:sigma,:rank,:df,:alpha,:half_minutes]
    columns = [FIT_FIELDS..., :vol10,:signed1,:loss]
    averages = combine(groupby(runs, keys), columns .=> mean; renamecols=false)
    sort!(averages, [:depth,:loss,:rank])
    CSV.write(joinpath(GARCH_FIT_FOLDER,"$split-by-seed.csv"),runs)
    CSV.write(joinpath(GARCH_FIT_FOLDER,"$split-components.csv"),DataFrame(components))
    CSV.write(joinpath(GARCH_FIT_FOLDER,"$split-summary.csv"),averages)
    if split == "train"
        choices = combine(groupby(averages,:depth),first)
        CSV.write(joinpath(GARCH_FIT_FOLDER,"choices.csv"),choices)
    end
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    command = ARGS[1]
    if command == "targets"
        spytargets(ARGS[2])
    elseif command == "screen"
        screenfit()
    elseif command == "select"
        assessfit("train")
    elseif command == "report"
        assessfit("validation")
    elseif command in ("train","validate","validate-baseline")
        depth,sigma = FIT_SCALES[parse(Int,ARGS[2])]
        seed = parse(Int,last(ARGS))
        if command == "train"
            @assert seed in FIGURE_SEEDS
            rank = parse(Int,ARGS[3])
        elseif command == "validate"
            @assert seed in CHECK_SEEDS
            choices = CSV.read(joinpath(GARCH_FIT_FOLDER,"choices.csv"),DataFrame)
            rank = only(choices.rank[choices.depth .== depth])
        else
            @assert seed in CHECK_SEEDS
            rank = 0
        end
        fitmarket(depth,sigma,finalist(depth,rank),seed)
    else
        error("Unknown calibration command: $command")
    end
end
