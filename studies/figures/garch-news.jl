# Run from the repository root: julia --project=studies studies/figures/garch-news.jl jitter5 11
include(joinpath(@__DIR__, "periodic-news.jl"))

const GARCH_FOLDER = joinpath(@__DIR__, "results", "garch-news")
const GARCH_DF = 6
const GARCH_ALPHA = 0.009
const GARCH_PERSISTENCE = 0.5^(1 / 1800)
const GARCH_BETA = GARCH_PERSISTENCE - GARCH_ALPHA
const GARCH_OMEGA = 1 - GARCH_PERSISTENCE
const ORIGINAL_GARCH = (df=GARCH_DF, alpha=GARCH_ALPHA, beta=GARCH_BETA, omega=GARCH_OMEGA)
const GARCH_FIT_FOLDER = joinpath(@__DIR__, "results", "garch-calibration")
const NONPERIODIC_FOLDER = joinpath(@__DIR__, "results", "nonperiodic-news")
const NEWS_STRENGTH_FOLDER = joinpath(@__DIR__, "results", "news-strength")
const NEWS_SCORE_HALF_LIFE = 60.0
const OSCILLATION_WINDOW = (2 * SESSION_SECONDS + 60):(2 * SESSION_SECONDS + 123 * 60)

"""
    garchfitfolder(arm, news_weight, depth, sigma, dynamics, seed, news_seed)

Locate a full calibration run by its market, news, and dealer settings.

### Arguments
- `arm`, `news_weight`, and `news_seed` select the news feed.
- `depth`, `sigma`, and `dynamics` select the dealer inventory, shock size, and variance process.
- `seed` selects the market replicate.

### Returns
The folder for the simulated bars.

### Example
`garchfitfolder("continuous", 0.01, 35.0, 0.12, dynamics(6, 0.025, 30), 11, 11)`

### Throws
None.
"""
function garchfitfolder(arm, news_weight, depth, sigma, dynamics, seed, news_seed)
    return joinpath(GARCH_FIT_FOLDER, "runs",
        "$arm-weight-$news_weight-depth-$depth-vol-$sigma-df-$(dynamics.df)-alpha-$(dynamics.alpha)-half-$(dynamics.half_minutes)-market-$seed-news-$news_seed")
end

"""
    randomnewsscores(seed, seconds; half_life = NEWS_SCORE_HALF_LIFE) -> Vector{Float64}

Draw a stationary Gaussian autoregression at one-second intervals on a stream independent of
the dealer and traders. Its hyperbolic tangent is the external news score. Bullish and bearish
scores can each strengthen, fade or change sign at any update.

### Arguments
- `seed`, `seconds`: market seed and number of news observations.
- `half_life`: seconds for the expected deviation of the underlying Gaussian process to halve.

### Returns
- The news scores in the interval from −1 to +1.

### Example
`randomnewsscores(11, 600)`

### Throws
An assertion fails for a nonfinite or nonpositive half-life or a negative duration.
"""
function randomnewsscores(seed, seconds; half_life = NEWS_SCORE_HALF_LIFE)::Vector{Float64}
    @assert isfinite(half_life) && half_life > 0 && seconds >= 0
    rng = Xoshiro(80_000 + seed)
    persistence = 0.5^(1 / half_life)
    innovation_sd = sqrt(1 - persistence^2)
    state = randn(rng)
    scores = Vector{Float64}(undef, seconds)
    for t in eachindex(scores)
        state = persistence * state + innovation_sd * randn(rng)
        scores[t] = tanh(state)
    end
    return scores
end

"""
    dealershock(normal, denominator_rng, h, dynamics = ORIGINAL_GARCH) -> Tuple

Scale a standard normal draw by an independent chi-square draw to give a unit-variance Student-t
innovation. The resulting shock updates the conditional variance for the next second.

### Arguments
- `normal`, `denominator_rng`: the matched Gaussian shock in standard units and an independent random stream.
- `h`: the conditional variance in units of the dealer's long-run per-second variance.
- `dynamics`: the Student-t degrees of freedom and the GARCH coefficients.

### Returns
- The shock in long-run standard-deviation units and the conditional variance for the next second.

### Example
`dealershock(1.0, Xoshiro(1), 1.0)`

### Throws
A negative conditional variance gives a square-root error.
"""
function dealershock(normal, denominator_rng, h, dynamics = ORIGINAL_GARCH)::Tuple
    chi_squared = 0.0
    for i in 1:dynamics.df
        chi_squared += randn(denominator_rng)^2
    end
    shock = sqrt(h) * normal * sqrt((dynamics.df - 2) / chi_squared)
    next_h = dynamics.omega + dynamics.alpha * shock^2 + dynamics.beta * h
    return shock, next_h
end

"""
    garchmarket(arm, seed; trace_window = nothing, news_weight = NEWS_BETA, news_seed = seed,
                dealer_depth = nothing, annual_dealer_volatility = nothing, dynamics = nothing) -> Nothing

Start with neutral news and Gaussian dealer shocks. At the branch point start the Student-t
GARCH dealer and apply the chosen news feed to entering traders. The variance process uses
eight hours of independent draws to initialize its state. For a given market seed and set of
GARCH parameters, all news arms and market depths share the same standardized dealer shocks.

### Arguments
- `arm`: neutral, an archived random-duration treatment, continuous random news ("continuous"),
  or the sign of the same continuous news path ("sign-only").
- `seed`: the market and graph seed. The calibration also accepts fresh seeds.
- `news_weight`, `news_seed`: for continuous news, the coefficient multiplying the news score
  in the entrant lean and the seed of the news path. Changing either writes a separate run.
- `dealer_depth`, `annual_dealer_volatility`: optional dealer shares per trader at initialization
  and annual standard deviation of the dealer shock. Overrides apply from the start of warmup.
- `dynamics`: an optional calibration setting with degrees of freedom, shock weight, variance
  half-life in minutes, and the corresponding GARCH coefficients.
- `trace_window`: optional range of elapsed seconds to replay. Each minute close through the
  window must match the archived run. The replay stops at the end of the window.

### Returns
- `nothing`. A full run saves minute closes and shocks. A window replay saves second-level
  prices, news, orders, and net shares sold by the dealer. The nonperiodic feeds also save this
  detail for the earlier figure's window during a full run.

### Example
`garchmarket("neutral", 11)`

### Throws
An assertion fails if the controls disagree with the saved warmup or Gaussian dealer shocks.
"""
function garchmarket(arm, seed; trace_window::Union{Nothing,UnitRange{Int}} = nothing,
                     news_weight = NEWS_BETA, news_seed = seed, dealer_depth = nothing,
                     annual_dealer_volatility = nothing, dynamics = nothing)::Nothing
    checkthreads()
    nonperiodic = arm in ("continuous", "sign-only")
    has_control = seed in FIGURE_SEEDS
    @assert has_control || (dynamics !== nothing && arm == "continuous" && seed > 0)
    @assert nonperiodic || arm == "neutral" || haskey(RANDOM_SPELL_WIDTHS, arm)
    root_folder = GARCH_FOLDER
    if nonperiodic
        root_folder = NONPERIODIC_FOLDER
    end
    folder = joinpath(root_folder, "$arm-$seed")
    sensitivity = news_weight != NEWS_BETA || news_seed != seed
    @assert isfinite(news_weight) && news_weight >= 0
    if sensitivity
        @assert arm == "continuous"
        folder = joinpath(NEWS_STRENGTH_FOLDER, "weight-$news_weight-market-$seed-news-$news_seed")
    end
    label = "grid-$seed"
    root = joinpath(@__DIR__, "results", "panic-news-dealer-noise")
    template = label
    if !has_control
        template = "grid-$(first(FIGURE_SEEDS))"
    end
    config = TOML.parsefile(joinpath(root, template, "settings.toml"))
    settings = (; (Symbol(key) => value for (key, value) in config["market"])...)
    settings = withreplicate(settings, seed)
    noise = config["dealer_noise"]
    calibrated = dealer_depth !== nothing || annual_dealer_volatility !== nothing
    annual_sigma = something(annual_dealer_volatility, noise["annual_volatility"])
    settings = merge(settings, (depth = something(dealer_depth, settings.depth),))
    @assert isfinite(annual_sigma) && annual_sigma >= 0
    specification = something(dynamics, ORIGINAL_GARCH)
    if dynamics !== nothing
        folder = garchfitfolder(arm, news_weight, settings.depth, annual_sigma, dynamics, seed, news_seed)
    elseif calibrated
        folder = joinpath(@__DIR__, "results", "scale-calibration",
            "$arm-weight-$news_weight-depth-$(settings.depth)-vol-$annual_sigma-market-$seed-news-$news_seed")
    end
    mkpath(folder)
    market = buildmarket(settings)
    bull = buildentrymix(merge(settings, (lean = NEWS_BETA,)))
    bear = buildentrymix(merge(settings, (lean = -NEWS_BETA,)))
    seconds = FACTS_SESSIONS * SESSION_SECONDS
    feed = zeros(Int8, seconds)
    if nonperiodic
        feed = randomnewsscores(news_seed, seconds)
        if arm == "sign-only"
            feed .= sign.(feed)
        end
    elseif arm != "neutral"
        spells = CSV.read(joinpath(RANDOM_SPELL_FOLDER, "$arm-$seed", "spells.csv"), DataFrame)
        @assert sum(spells.observed_seconds) == seconds
        for spell in eachrow(spells)
            feed[spell.start:(spell.start + spell.observed_seconds - 1)] .= spell.sign
        end
    end

    # Replay the same standard normal draws for every initial depth and shock scale.
    normal_rng = Xoshiro(noise["seed"] - config["market"]["seed"] + seed)
    sigma_min = noise["annual_volatility"] / sqrt(noise["steps_per_year"])
    shock_scale = annual_sigma / noise["annual_volatility"]
    scale = sqrt(1 / 60)
    sigma_sec = sigma_min * scale * shock_scale
    original, control = DataFrame(), DataFrame()
    if has_control
        original = CSV.read(joinpath(root, "recovery", "one-second", label * ".csv"), DataFrame)
        control = CSV.read(joinpath(FACTS_FOLDER, label, "minutes.csv"), DataFrame)
    end
    for t in 1:FACTS_PREFIX
        gaussian = sigma_min * randn(normal_rng) * scale
        market.dealer.cash *= exp(gaussian * shock_scale)
        step = step!(market, t)
        if has_control
            @assert gaussian == original.dealer_log_shock[t]
            if settings.depth == config["market"]["depth"] && shock_scale == 1
                @assert step.price == original.neutral_price[t]
            end
        end
    end

    # Initialize volatility using independent prehistory. The market never sees these past draws.
    past_rng = Xoshiro(60_000 + seed)
    denom_rng = Xoshiro(50_000 + seed)
    h = 1.0
    for i in 1:(8 * 3600)
        _, h = dealershock(randn(past_rng), denom_rng, h, specification)
    end
    news_sum, gaussian_sum, shock_sum, variance_sum = 0, 0.0, 0.0, 0.0
    start_price = dealerprice(market.dealer)
    accumulated_shock = 0.0
    rows = NamedTuple[]
    stop = seconds
    archived = DataFrame()
    trace = NamedTuple[]
    recorded = trace_window
    if nonperiodic && trace_window === nothing
        recorded = OSCILLATION_WINDOW
    end
    if trace_window !== nothing
        @assert 1 <= first(trace_window) <= last(trace_window) <= seconds
        stop = last(trace_window)
        archived = CSV.read(joinpath(folder, "minutes.csv"), DataFrame)
    end
    for elapsed in 1:stop
        if arm == "continuous" || (arm == "sign-only" && feed[elapsed] == 0)
            setentrymix!(market, buildentrymix(merge(settings, (lean = news_weight * feed[elapsed],))))
        elseif feed[elapsed] == 1
            setentrymix!(market, bull)
        elseif feed[elapsed] == -1
            setentrymix!(market, bear)
        end
        normal = randn(normal_rng)
        gaussian_sum += sigma_min * normal * scale
        variance_sum += sigma_sec^2 * h
        standardized, h = dealershock(normal, denom_rng, h, specification)
        shock = sigma_sec * standardized
        market.dealer.cash *= exp(shock)
        step = step!(market, FACTS_PREFIX + elapsed)
        @assert isfinite(step.price) && step.price > 0
        if recorded !== nothing && elapsed in recorded
            observation = (; elapsed, news = feed[elapsed], price = step.price, shock,
                new_buys = step.buys, new_sells = step.sells, net_dealer_sales = step.dealer)
            if sensitivity
                observation = merge(observation, (; dealer_shares = market.dealer.shares, entrants = step.left))
            end
            push!(trace, observation)
        end
        news_sum += feed[elapsed]
        shock_sum += shock
        if rem(elapsed, 60) == 0
            bar = div(elapsed, 60)
            if has_control
                @assert gaussian_sum == control.dealer_log_shock[bar]
            end
            accumulated_shock += shock_sum
            if trace_window !== nothing
                @assert step.price == archived.price[bar] && shock_sum == archived.dealer_shock[bar]
            end
            push!(rows, (; day = cld(elapsed, SESSION_SECONDS), elapsed, news_sum, price = step.price,
                dealer_price = start_price * exp(accumulated_shock), dealer_shock = shock_sum,
                dealer_variance = variance_sum, gaussian_shock = gaussian_sum * shock_scale))
            news_sum, gaussian_sum, shock_sum, variance_sum = 0, 0.0, 0.0, 0.0
        end
        if rem(elapsed, SESSION_SECONDS) == 0
            println(arm, "-", seed, " completed session ", div(elapsed, SESSION_SECONDS))
            flush(stdout)
        end
    end
    if recorded !== nothing
        CSV.write(joinpath(folder, "seconds-$(first(recorded))-$(last(recorded)).csv"), DataFrame(trace))
    end
    if trace_window !== nothing
        return nothing
    end
    CSV.write(joinpath(folder, "minutes.csv.partial"), DataFrame(rows))
    mv(joinpath(folder, "minutes.csv.partial"), joinpath(folder, "minutes.csv"); force = true)
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    garchmarket(ARGS[1], parse(Int, ARGS[2]))
end
