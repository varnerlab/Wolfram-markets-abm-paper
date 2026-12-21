# Run from the repository root: julia --project=studies studies/figures/periodic-news.jl uneven 11
include(joinpath(@__DIR__, "one-second-stylized-facts.jl"))

const REPEAT_FOLDER = joinpath(@__DIR__, "results", "periodic-news")
const REPEAT_SECONDS = 122
const SESSION_SECONDS = FACTS_MINUTES * 60
const RANDOM_SPELL_WIDTHS = Dict("jitter5" => 5, "jitter30" => 30, "jitter60" => 60)
const RANDOM_SPELL_FOLDER = joinpath(@__DIR__, "results", "random-spell-news")

"""
    randomspells(firstsign, seed, seconds, halfwidth) -> Tuple

Alternate the news sign after each independently drawn duration. Durations are discrete uniform
with mean 61 seconds. The feed has its own random stream. For a given seed each width uses the
same uniform draw for the corresponding spell.

### Arguments
- `firstsign`, `seed`: the initial news sign and the seed identifying the grid market.
- `seconds`, `halfwidth`: the length of the record and the maximum departure from 61 seconds.

### Returns
- The feed and a table of spell starts, signs, sampled durations and observed durations. The last
  spell ends at the observation boundary if the sampled duration extends beyond the record.

### Example
`randomspells(1, 11, 140400, 30)`

### Throws
An assertion fails if the sign, duration or width is outside its supported range.
"""
function randomspells(firstsign, seed, seconds, halfwidth)::Tuple
    @assert firstsign in (-1, 1) && seconds > 0 && 0 <= halfwidth <= 60
    rng = Xoshiro(40_000 + seed)
    feed = Vector{Int8}(undef, seconds)
    rows = NamedTuple[]
    firstsecond = 1
    direction = firstsign
    while firstsecond <= seconds
        duration = 61 - halfwidth + floor(Int, rand(rng) * (2 * halfwidth + 1))
        lastsecond = min(seconds, firstsecond + duration - 1)
        feed[firstsecond:lastsecond] .= direction
        push!(rows, (; start = firstsecond, sign = direction, sampled_seconds = duration,
            observed_seconds = lastsecond - firstsecond + 1))
        firstsecond = lastsecond + 1
        direction = -direction
    end
    return feed, DataFrame(rows)
end

"""
    repeatfeed(arm, seed, seconds) -> Vector{Int8}

Build a balanced binary feed. The regular feed changes sign every 61 seconds. The uneven feed
changes sign eight times in the same 122-second cycle. The shuffled feed uses the same number
of seconds of each sign with a random permutation independent of the market and dealer.

### Arguments
- `arm`: "regular", "uneven", or "shuffled".
- `seed`, `seconds`: the market seed and the even length of the experiment in seconds.

### Returns
- One news value per second, with equal counts of +1 and -1.

### Example
`repeatfeed("uneven", 11, 140400)`

### Throws
An assertion fails for an unknown arm or a duration that cannot be balanced.
"""
function repeatfeed(arm, seed, seconds)::Vector{Int8}
    @assert iseven(seconds)
    if arm == "shuffled"
        feed = repeat(Int8[-1, 1], div(seconds, 2))
        shuffle!(Xoshiro(30_000 + seed), feed)
        return feed
    end
    @assert arm in ("regular", "uneven")
    durations = (61, 61)
    if arm == "uneven"
        durations = (5, 11, 17, 3, 8, 29, 31, 18)
    end
    cycle = Int8[]
    for (i, duration) in enumerate(durations)
        append!(cycle, fill(Int8((-1)^(i-1)), duration))
    end
    @assert length(cycle) == REPEAT_SECONDS && sum(cycle) == 0
    # Choose the starting phase using only the feed so the final partial cycle also balances.
    tail = rem(seconds, REPEAT_SECONDS)
    for offset in seed:(seed + REPEAT_SECONDS - 1)
        if sum(cycle[mod1.(offset .+ (1:tail), REPEAT_SECONDS)]) == 0
            feed = cycle[mod1.(offset .+ (1:seconds), REPEAT_SECONDS)]
            @assert sum(feed) == 0
            return feed
        end
    end
    error("No balanced starting phase")
end

"""
    periodicmarket(arm, seed) -> Nothing

Replay the saved grid market through its neutral warmup. Apply the selected feed to the entry
mix and advance six sessions using the archived dealer shock sequence. Record closes on both
60-second and 61-second clocks starting at each session boundary.

### Arguments
- `arm`: the repeating or shuffled feed, or a random-duration feed named jitter5, jitter30 or jitter60.
  The number gives the maximum departure from 61 seconds.
- `seed`: one of the two grid-market seeds.

### Returns
- `nothing`. The experiment saves bar closes and the first ten minutes of second-level prices.
  Each random-duration run also records every news spell.

### Example
`periodicmarket("regular", 11)`

### Throws
An assertion fails if the warmup differs from the neutral run or a dealer shock total differs.
"""
function periodicmarket(arm, seed)::Nothing
    checkthreads()
    @assert seed in FIGURE_SEEDS
    label = "grid-$seed"
    random_duration = haskey(RANDOM_SPELL_WIDTHS, arm)
    results_root = REPEAT_FOLDER
    if random_duration
        results_root = RANDOM_SPELL_FOLDER
    end
    folder = joinpath(results_root, "$arm-$seed")
    mkpath(folder)
    root = joinpath(@__DIR__, "results", "panic-news-dealer-noise")
    config = TOML.parsefile(joinpath(root, label, "settings.toml"))
    settings = (; (Symbol(key) => value for (key, value) in config["market"])...)
    original = CSV.read(joinpath(root, "recovery", "one-second", label * ".csv"), DataFrame)
    neutral = CSV.read(joinpath(FACTS_FOLDER, label, "minutes.csv"), DataFrame)
    noise = config["dealer_noise"]
    rng = Xoshiro(noise["seed"])
    sigma = noise["annual_volatility"] / sqrt(noise["steps_per_year"])
    scale = sqrt(1 / 60)
    market = buildmarket(settings)
    bear = buildentrymix(merge(settings, (lean = -NEWS_BETA,)))
    bull = buildentrymix(merge(settings, (lean = NEWS_BETA,)))
    seconds = FACTS_SESSIONS * SESSION_SECONDS
    if random_duration
        # Start at the same sign as the matched fixed-clock market.
        firstsign = first(repeatfeed("regular", seed, seconds))
        feed, spells = randomspells(firstsign, seed, seconds, RANDOM_SPELL_WIDTHS[arm])
        CSV.write(joinpath(folder, "spells.csv"), spells)
    else
        feed = repeatfeed(arm, seed, seconds)
    end
    widths = (60, 61)
    news_sum = zeros(Int, length(widths))
    shock_sum = zeros(length(widths))
    bars = NamedTuple[]
    detail = NamedTuple[]
    for t in 1:(FACTS_PREFIX + seconds)
        elapsed = t - FACTS_PREFIX
        if elapsed > 0
            if feed[elapsed] == 1
                setentrymix!(market, bull)
            else
                setentrymix!(market, bear)
            end
        end
        shock = sigma * randn(rng) * scale
        market.dealer.cash *= exp(shock)
        step = step!(market, t)
        if elapsed <= 0
            @assert step.price == original.neutral_price[t] && shock == original.dealer_log_shock[t]
            continue
        end
        @assert isfinite(step.price) && step.price > 0
        day = cld(elapsed, SESSION_SECONDS)
        local_second = mod1(elapsed, SESSION_SECONDS)
        if elapsed <= 600
            push!(detail, (; elapsed, feed = feed[elapsed], price = step.price))
        end
        for (j, width) in enumerate(widths)
            if local_second == 1
                news_sum[j] = 0
                shock_sum[j] = 0.0
            end
            news_sum[j] += feed[elapsed]
            shock_sum[j] += shock
            if rem(local_second, width) == 0
                if width == 60
                    @assert shock_sum[j] == neutral.dealer_log_shock[div(elapsed, 60)]
                end
                push!(bars, (; width, day, elapsed, price = step.price, news_sum = news_sum[j], dealer_shock = shock_sum[j]))
                news_sum[j] = 0
                shock_sum[j] = 0.0
            end
        end
        if local_second == SESSION_SECONDS
            println(arm, "-", seed, " completed session ", day)
            flush(stdout)
        end
    end
    CSV.write(joinpath(folder, "first-ten-minutes.csv"), DataFrame(detail))
    CSV.write(joinpath(folder, "bars.csv"), DataFrame(bars))
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    periodicmarket(ARGS[1], parse(Int, ARGS[2]))
end
