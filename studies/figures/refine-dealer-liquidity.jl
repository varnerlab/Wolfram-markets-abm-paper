# Run from the repository root with julia --project=studies -t 8 studies/figures/refine-dealer-liquidity.jl
include(joinpath(@__DIR__, "dealer-liquidity-tails.jl"))

# Use the existing SPY comparison as a calibration target and reserve 40 new market seeds for confirmation.
const REFINE_DIR = joinpath(LIQUIDITY_DIR,"refinement")
const REFINE_DEPTHS = (2200, 2800)
const REFINE_WIDTHS = (0.575, 0.600, 0.625)
const REFINE_SEEDS = 1701:1740

# Compare every observed six-session distribution to the same frozen SPY training curve used previously.
function refinedrun(depth,width,seed,target_curve)

    # Keep both dealers on the common liquidity rule and use the original one-minute transaction prices.
    result = liquidityrun(depth,width,"common",seed)
    days = [growthrates(day.last_trade) for day in groupby(result.prices,:session)]
    curve = standardizedcurve(days)
    gap = 100 * maximum(abs.(curve .- target_curve)) # largest difference in cumulative probability, in percentage points
    return (; stats=(; result.stats..., cdf_gap_pp=gap), prices=result.prices, curve)
end

# Choose a candidate close to the SPY kurtosis target while checking growth-rate scale, tails and overall shape.
function refineranking(stats,spy)

    # Use the published later-period SPY median and its observed six-session ranges as calibration data.
    reference = Dict(Symbol(r.measure) => r for r in eachrow(spy))
    ranking = combine(groupby(stats,[:depth,:width])) do sample

        # Standardized tail frequencies, raw scale and signed dependence must stay in the middle 80% of SPY windows.
        fields = (:sd_bp,:tail3,:tail5,:signed1)
        passes = all(f -> reference[f].p10 <= median(sample[!,f]) <= reference[f].p90, fields)
        passes &= median(sample.cdf_gap_pp) <= reference[:cdf_gap_pp].p90
        error = abs(median(sample.kurtosis) - reference[:kurtosis].median)
        (; passes, kurtosis=median(sample.kurtosis), error, sd_bp=median(sample.sd_bp),
            tail3=median(sample.tail3), tail5=median(sample.tail5), cdf_gap_pp=median(sample.cdf_gap_pp))
    end

    # Rank qualifying candidates first. If none qualify, the table still shows the closest attempted match.
    return sort(ranking,[:passes,:error,:width,:depth]; rev=[true,false,false,false])
end

# Estimate uncertainty in the old-versus-new median difference by resampling whole matched market seeds.
function pairedtailcheck(stats, target)

    # Each pair covers the same six sessions and shares its dealer, news, trader, and liquidity random streams.
    old = sort(stats[stats.setting .== "original",:],:seed)
    new = sort(stats[stats.setting .== "refined",:],:seed)
    @assert old.seed == new.seed == collect(REFINE_SEEDS)
    rng = Xoshiro(726_401)
    changes = Float64[]
    gains = Float64[]
    for i in 1:10_000

        # Carry both settings together when sampling entire six-session runs with replacement.
        indices = rand(rng,eachindex(old.seed),nrow(old))
        a = median(old.kurtosis[indices])
        b = median(new.kurtosis[indices])
        push!(changes,b-a)
        push!(gains,abs(a-target)-abs(b-target))
    end
    a, b = median(old.kurtosis), median(new.kurtosis)
    return DataFrame(measure=["median change","reduction in absolute target error"],
        estimate=[b-a,abs(a-target)-abs(b-target)], lower95=[quantile(changes,.025),quantile(gains,.025)],
        upper95=[quantile(changes,.975),quantile(gains,.975)])
end

# Execute a fixed local search and independently rerun both the selected rule and the original rule.
function refineliquidity()

    # Reuse saved empirical curves and benchmarks without rereading or changing the underlying SPY data.
    mkpath(REFINE_DIR)
    curves = CSV.read(joinpath(LIQUIDITY_DIR,"cdf-curves.csv"),DataFrame)
    target = sort(curves[curves.condition .== "SPY train",:],:growth_in_sd)
    @assert target.growth_in_sd == -6:0.025:6
    reference = CSV.read(joinpath(LIQUIDITY_DIR,"comparison.csv"),DataFrame)
    spy = reference[reference.condition .== "SPY validation",:]
    original = first(CSV.read(joinpath(LIQUIDITY_DIR,"screen-ranking.csv"),DataFrame))
    screen_jobs = [(d,w,s) for d in REFINE_DEPTHS for w in REFINE_WIDTHS for s in LIQUIDITY_CHECK]
    rows = Vector{NamedTuple}(undef,length(screen_jobs))
    Threads.@threads :dynamic for i in eachindex(screen_jobs)

        # Retain only the scores while screening, since each candidate is assessed on exactly the same seeds.
        rows[i] = refinedrun(screen_jobs[i]...,target.median).stats
        println("Screen ", screen_jobs[i])
        flush(stdout)
    end
    screen = DataFrame(rows)
    ranking = refineranking(screen,spy)
    CSV.write(joinpath(REFINE_DIR,"screen-by-seed.csv"),screen)
    CSV.write(joinpath(REFINE_DIR,"ranking.csv"),ranking)
    winner = first(ranking)
    println("Frozen candidate ", winner.depth, " ",winner.width,". Screening criteria passed: ",winner.passes)
    flush(stdout)

    # Always evaluate the frozen candidate and the original model together on untouched simulation seeds.
    cases = [("original",original.depth,original.width),("refined",winner.depth,winner.width)]
    jobs = [(label,d,w,s) for s in REFINE_SEEDS for (label,d,w) in cases]
    runs = Vector{NamedTuple}(undef,length(jobs))
    Threads.@threads :dynamic for i in eachindex(jobs)

        # Each seed supplies both conditions, and neither confirmation result affects candidate selection.
        label,d,w,s = jobs[i]
        run = refinedrun(d,w,s,target.median)
        runs[i] = (; stats=(; setting=label,run.stats...),run.prices,run.curve)
        println("Confirm ",label," ",s)
        flush(stdout)
    end
    stats = DataFrame([r.stats for r in runs])
    CSV.write(joinpath(REFINE_DIR,"confirm-by-seed.csv"),stats)
    CSV.write(joinpath(REFINE_DIR,"confirmation-minutes.csv"),reduce(vcat,[r.prices for r in runs]))

    # Save the range of each metric and make the empirical comparison directly available alongside the runs.
    profiles = select(spy,:condition,:measure,:samples,:p10,:median,:p90)
    field_names = Symbol.(profiles.measure)
    curves_out = curves[curves.condition .== "SPY validation",:]
    for group in groupby(stats,:setting)

        # Each percentile describes variability across market seeds, with six sessions in every run.
        label = first(group.setting)
        for field in field_names

            # Record signed quantiles as well as extreme-event frequencies and the raw size of price moves.
            values = group[!,field]
            lo,mid,hi = quantile(values,[.1,.5,.9])
            push!(profiles,(label,string(field),length(values),lo,mid,hi))
        end

        # Preserve the full distribution for the figure author.
        matrix = reduce(hcat,[r.curve for r in runs if r.stats.setting == label])
        for (i,z) in pairs(target.growth_in_sd)
            lo,mid,hi = quantile(view(matrix,i,:),[.1,.5,.9])
            push!(curves_out,(label,z,lo,mid,hi))
        end
    end
    CSV.write(joinpath(REFINE_DIR,"comparison.csv"),profiles)
    CSV.write(joinpath(REFINE_DIR,"cdf-curves.csv"),curves_out)
    benchmark = only(spy.median[spy.measure .== "kurtosis"])
    CSV.write(joinpath(REFINE_DIR,"paired-kurtosis.csv"),pairedtailcheck(stats,benchmark))
end

# Run the refinement only when this file is invoked as the program.
if abspath(PROGRAM_FILE) == @__FILE__
    refineliquidity()
end
