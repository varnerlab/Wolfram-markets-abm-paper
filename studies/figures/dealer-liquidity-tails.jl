# Run "screen" followed by "confirm" with julia --project=studies -t 8 and SPY_ONE_MINUTE_FILE set.
include(joinpath(@__DIR__, "two-exchange-experiment.jl"))

# Fix the training grid, random seeds and evaluation rules before inspecting the confirmation paths.
const LIQUIDITY_DIR = joinpath(@__DIR__, "results", "dealer-liquidity-tails")
const LIQUIDITY_TRAIN = 1401:1404
const LIQUIDITY_CHECK = 1501:1512
const DEALER_VOL = 0.06
const RESERVE_MULTIPLE = 8
const MEAN_SPELL_SECONDS = 120

# The same desk owns its quoted shares and cash and the shares and cash it holds in reserve.
function postfraction!(dealer, fraction, reserve_shares, reserve_cash, venue; share_cap=Inf)

    # Value a transfer at the desk's price immediately before posting to preserve that price.
    price = dealerprice(dealer)
    total_cash = dealer.cash + reserve_cash[venue]
    total_shares = dealer.shares + reserve_shares[venue]
    available = dealer.shares + min(reserve_shares[venue], floor(reserve_cash[venue] / price))
    target = clamp(min(floor(available * fraction), share_cap), 2.0, available)
    transfer = target - dealer.shares
    dealer.shares = target
    dealer.cash += price * transfer
    reserve_shares[venue] -= transfer
    reserve_cash[venue] -= price * transfer

    # The transfer changes neither ownership nor the price. Every one-share fill uses the live pool.
    @assert dealer.shares + reserve_shares[venue] == total_shares && reserve_shares[venue] >= 0
    @assert isapprox(dealer.cash + reserve_cash[venue], total_cash; rtol=1e-12)
    @assert reserve_cash[venue] >= -1e-7 && isapprox(dealerprice(dealer), price; rtol=1e-10)
end

# On a random second the dealer revises how much inventory and cash it offers for trading.
function postingrule(seed, width, coupling)

    # Separate random streams let the two desks share a liquidity decision or draw independently.
    rngs = (Xoshiro(90_000 + seed), Xoshiro(100_000 + seed))
    idle_shares = zeros(2)
    idle_cash = zeros(2)
    function prepare!(pilot,t, withdraw_half=false)

        # A common decision changes both pools. In the independent case market B draws its own times and sizes.
        draws = coupling == "independent" ? 2 : 1
        for draw in 1:draws

            # A geometric waiting time gives unpredictable spell lengths, averaging two minutes.
            rng = rngs[draw]
            if t == 1 || (width > 0 && rand(rng) < 1 / MEAN_SPELL_SECONDS)

                # Width is the standard deviation of log posted depth before the balance-sheet cap.
                fraction = min(1.0, exp(width * randn(rng)) / RESERVE_MULTIPLE)
                desks = coupling == "independent" ? (draw:draw) : (1:2)
                for venue in desks

                    # Move shares and matching cash between the quoting pool and this desk's reserve.
                    postfraction!(pilot.markets[venue].dealer, fraction, idle_shares, idle_cash, venue)
                end
            end
        end

        # On an earnings release, reduce both active pools once, conserving the desk's assets.
        if withdraw_half

            # The next scheduled posting decision again uses the ordinary fraction.
            for (venue, market) in pairs(pilot.markets)

                # A desk already at or below the minimum has nothing to withdraw.
                if market.dealer.shares <= 2
                    continue
                end
                cap = max(2.0, floor(market.dealer.shares / 2)) # retain the existing two-share minimum
                postfraction!(market.dealer, 1.0, idle_shares, idle_cash, venue; share_cap=cap)
                @assert market.dealer.shares == cap
            end
        end
    end
    return prepare!
end

# Compare size, the signed distribution from its center out to both tails, and standardized extreme moves.
function shapemetrics(days)

    # Standardize pooled within-session growth rates once for each six-session sample.
    values = reduce(vcat,days)
    sd = std(values; corrected=false)
    z = (values .- mean(values)) ./ sd
    q = quantile(z,[0.005,0.025,0.10,0.25,0.50,0.75,0.90,0.975,0.995])
    return (; sd_bp=10_000 * sd, kurtosis=excesskurtosis(days), tail3=100*tailshare(days,3.0),
        tail5=100*tailshare(days,5.0), q005=q[1], q025=q[2], q10=q[3], q25=q[4], q50=q[5],
        q75=q[6], q90=q[7], q975=q[8], q995=q[9], signed1=pooledautocorrelation(days,1),
        abs10=pooledautocorrelation(days,10; absolute=true))
end

# Record the fraction of growth rates at or below each threshold across the observed distribution.
function standardizedcurve(days)

    # A threshold of zero is the sample mean and one unit is the sample standard deviation.
    values = sort!(reduce(vcat,days))
    center = mean(values)
    sd = std(values; corrected=false)
    return [searchsortedlast(values,center + z*sd)/length(values) for z in -6:0.025:6]
end

# Match the original SPY training and validation windows without crossing an overnight boundary.
function spyshapes(curves=nothing)

    # Verify minute adjacency and the previously recorded dates and number of observations in each split.
    bars = JLD2.load(ENV["SPY_ONE_MINUTE_FILE"], "dataset")
    dates = unique(Date.(bars.timestamp))
    @assert issorted(bars.timestamp) && all(x -> isfinite(x) && x > 0, bars.close)
    @assert all(i -> Date(bars.timestamp[i]) != Date(bars.timestamp[i-1]) ||
        bars.timestamp[i] - bars.timestamp[i-1] == Minute(1), 2:length(bars.timestamp))
    days = daygrowthrates(bars.timestamp,bars.close)
    cut = fld(7 * length(days),10)
    rows = NamedTuple[]
    for (period,indices) in (("train",1:cut), ("validation",(cut+1):length(days)))

        # Each observation uses six trading sessions from just one period.
        ref = only(eachrow(CSV.read(joinpath(GARCH_FIT_FOLDER,"spy-$period.csv"),DataFrame)))
        @assert dates[first(indices)] == ref.first_date && dates[last(indices)] == ref.last_date
        @assert sum(length,days[indices]) == ref.n
        for i in first(indices):(last(indices)-5)

            # All empirical samples keep their actual intraday minute closes.
            window = days[i:i+5]
            push!(rows, (; period, start_date=dates[i], shapemetrics(window)...))

            # Save the empirical distribution for the confirmation check when requested.
            if curves !== nothing
                push!(curves[period], standardizedcurve(window))
            end
        end
    end
    return DataFrame(rows)
end

# Compare full distribution curves against the typical training window, including at zero growth.
function confirmationreport(stats, prices, spy, curves)

    # The reference curve is the pointwise median across the training windows, frozen for every comparison.
    target = vec(median(reduce(hcat,curves["train"]);dims=2))
    distribution = NamedTuple[]
    by_condition = Dict("SPY " * k => copy(v) for (k,v) in curves)
    for (period,samples) in curves

        # The distance is a percentage-point gap in cumulative probability on the fixed threshold grid.
        for (i,curve) in pairs(samples)
            push!(distribution, (; condition="SPY $period", sample=i,
                cdf_gap_pp=100 * maximum(abs.(curve .- target))))
        end
    end

    # Measure each fresh run in the same units. Each session contributes 389 one-minute growth rates.
    for g in groupby(prices,[:coupling,:seed])
        days = [growthrates(session.last_trade) for session in groupby(g,:session)]
        curve = standardizedcurve(days)
        push!(get!(by_condition,first(g.coupling),Vector{Vector{Float64}}()),curve)
        gap = maximum(abs.(curve .- target))
        push!(distribution, (; condition=first(g.coupling), sample=first(g.seed), cdf_gap_pp=100*gap))
    end
    distances = DataFrame(distribution)
    CSV.write(joinpath(LIQUIDITY_DIR,"cdf-distances.csv"),distances)

    # Save the distribution itself so that the comparison can be plotted without reopening the SPY file.
    curves_table = NamedTuple[]
    for condition in sort(collect(keys(by_condition)))

        # Across windows, show the middle 80 percent of probabilities at each signed growth-rate threshold.
        matrix = reduce(hcat,by_condition[condition])
        for (i,z) in enumerate(-6:0.025:6)
            low, mid, high = quantile(view(matrix,i,:),[0.1,0.5,0.9])
            push!(curves_table,(; condition, growth_in_sd=z, p10=low, median=mid, p90=high))
        end
    end
    CSV.write(joinpath(LIQUIDITY_DIR,"cdf-curves.csv"), DataFrame(curves_table))

    # Compare centers and spreads across the independently seeded runs and overlapping SPY windows.
    summary = NamedTuple[]
    for (table,label) in ((stats,:coupling),(spy,:period))
        for group in groupby(table,label)

            # Join the descriptive distribution distances in sample order before computing percentiles.
            condition = string(first(group[!,label]))
            if label == :period
                condition = "SPY " * condition
            end
            gaps = distances.cdf_gap_pp[distances.condition .== condition]
            for field in (:sd_bp,:kurtosis,:tail3,:tail5,:q005,:q025,:q10,:q25,:q50,:q75,:q90,
                :q975,:q995,:signed1,:abs10,:cdf_gap_pp)

                # Use empirical percentiles to describe variability across samples.
                values = field == :cdf_gap_pp ? gaps : group[!,field]
                push!(summary,(; condition, measure=string(field), samples=length(values),
                    p10=quantile(values,0.1), median=median(values), p90=quantile(values,0.9)))
            end
        end
    end
    CSV.write(joinpath(LIQUIDITY_DIR,"comparison.csv"), DataFrame(summary))
end

# Run the trading engine itself and summarize the last trade in each minute across the two venues.
function liquidityrun(depth,width,coupling,seed)

    # Initially each desk owns eight times the nominal median posted inventory. The rest stays on its books.
    prepare! = postingrule(seed,width,coupling)
    run = routingexperiment(seed,true,true; depth=depth * RESERVE_MULTIPLE, dealer_vol=DEALER_VOL,
        prepare_dealers! = prepare!, replay_news=false)
    m = run.minutes
    @assert all(m.no_fill_seconds .< 60)
    days = [growthrates(day.last_trade) for day in groupby(m,:session)]
    prices = select(m,:session,:minute,:last_trade,:shares_a,:shares_b,:net_aa,:net_ab,:net_ba,:net_bb)
    meta = (; seed, depth, width, coupling)
    for (key,value) in pairs(meta)

        # Store the condition and the seed with each observed minute for subsequent distribution plots.
        prices[!,key] = fill(value,nrow(prices))
    end
    return (; stats=(; meta..., shapemetrics(days)...), prices)
end

# Score four aspects equally against SPY training medians, in units of each metric's training variation.
function trainingscore(runs,reference)

    # Keep the price scale, fourth moment, frequency of extremes and signed quantiles equally weighted.
    groups = ((:sd_bp,), (:kurtosis,), (:tail3,:tail5), (:q005,:q025,:q10,:q25,:q50,:q75,:q90,:q975,:q995))
    return mean(groups) do fields

        # Divide each error by half of the middle 80 percent range across six-session training windows.
        mean(fields) do field
            low, target, high = quantile(reference[!,field],[0.1,0.5,0.9])
            abs(median(runs[!,field]) - target) / ((high-low)/2)
        end
    end
end

# Screen against training data, then freeze the best condition before running the replication and controls.
if abspath(PROGRAM_FILE) == @__FILE__

    # Save the SPY sample windows and retain the same data split in both stages.
    mode = only(ARGS)
    @assert mode in ("screen","confirm")
    mkpath(LIQUIDITY_DIR)
    curves = Dict(s => Vector{Vector{Float64}}() for s in ("train","validation"))
    spy = spyshapes(mode == "confirm" ? curves : nothing)
    reference = filter(:period => ==("train"),spy)
    config_path = joinpath(LIQUIDITY_DIR,"screen-ranking.csv")
    if mode == "screen"

        # All nine candidates share four market seeds. None of the score terms reward volatility clustering.
        CSV.write(joinpath(LIQUIDITY_DIR,"spy-six-session-windows.csv"),spy)
        jobs = [(depth,width,"common",seed) for depth in (1400,2200,3000)
            for width in (0.55,0.80,1.05) for seed in LIQUIDITY_TRAIN]
    else

        # Repeat the selected model with new seeds and compare fixed and independently changing liquidity.
        winner = first(CSV.read(config_path,DataFrame))
        jobs = [(winner.depth,w,policy,seed) for (w,policy) in
            ((0.0,"fixed"),(winner.width,"independent"),(winner.width,"common")) for seed in LIQUIDITY_CHECK]
    end
    runs = Vector{NamedTuple}(undef,length(jobs))
    Threads.@threads :dynamic for i in eachindex(jobs)

        # Market, trader, dealer and liquidity streams belong to this run only.
        runs[i] = liquidityrun(jobs[i]...)
        println("Finished ",jobs[i])
        flush(stdout)
    end

    # The training ranking determines the single specification used in confirmation.
    stats = DataFrame([r.stats for r in runs])
    CSV.write(joinpath(LIQUIDITY_DIR,"$mode-by-seed.csv"), stats)
    if mode == "screen"
        ranking = combine(groupby(stats,[:depth,:width])) do runs
            (; score=trainingscore(runs,reference))
        end
        CSV.write(config_path,sort(ranking,:score))
    else

        # Preserve all actual minute closes, active inventories and signed order counts for the confirmed runs.
        prices = reduce(vcat,[r.prices for r in runs])
        CSV.write(joinpath(LIQUIDITY_DIR,"confirmation-minutes.csv"),prices)
        confirmationreport(stats, prices, spy, curves)
    end
end
