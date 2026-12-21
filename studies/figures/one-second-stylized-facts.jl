# Run one graph and seed, for example: julia --project=studies studies/figures/one-second-stylized-facts.jl grid 11
include(joinpath(@__DIR__, "panic-news.jl"))

const FACTS_PREFIX = FIGURE_PULSE_END + 10_000
const FACTS_SESSIONS = 6
const FACTS_MINUTES = 390
const FACTS_FOLDER = joinpath(@__DIR__, "results", "one-second-stylized-facts")

"""
    neutralminutes(graph, seed) -> DataFrame

Replay the neutral-feed market and verify every second of the existing recovery control. Extend it
under the same neutral entry mix and dealer volatility. Record the price at each subsequent minute
close and the sum of the independent dealer shocks in that minute.

### Arguments
- `graph`, `seed`: the graph type and seed of a saved one-second recovery experiment.

### Returns
- One row per simulated minute. Session labels specify the windows used in the SPY comparison.

### Example
`neutralminutes("grid", 11)`

### Throws
An assertion fails if a price or dealer shock differs from the archived control.
"""
function neutralminutes(graph, seed)::DataFrame
    root = joinpath(@__DIR__, "results", "panic-news-dealer-noise")
    label = string(graph, "-", seed)
    config = TOML.parsefile(joinpath(root, label, "settings.toml"))
    settings = (; (Symbol(key) => value for (key, value) in config["market"])...)
    original = CSV.read(joinpath(root, "recovery", "one-second", label * ".csv"), DataFrame)
    @assert settings.kind == graph && settings.seed == seed && settings.lean == 0
    @assert nrow(original) == FACTS_PREFIX && original.step == 1:FACTS_PREFIX
    market = buildmarket(settings)
    noise = config["dealer_noise"]
    rng = Xoshiro(noise["seed"])
    # This order of operations reproduces the one-second clock in the recovery run exactly.
    sigma_minute = noise["annual_volatility"] / sqrt(noise["steps_per_year"])
    scale = sqrt(1 / 60)
    rows = NamedTuple[]
    minute_shock = 0.0
    for t in 1:(FACTS_PREFIX + FACTS_SESSIONS * FACTS_MINUTES * 60)
        shock = sigma_minute * randn(rng) * scale
        market.dealer.cash *= exp(shock)
        step = step!(market, t)
        if t <= FACTS_PREFIX
            @assert step.price == original.neutral_price[t] && shock == original.dealer_log_shock[t]
            continue
        end
        # The market runs continuously. Session boundaries affect only the calculation of the statistics.
        elapsed = t - FACTS_PREFIX
        minute_shock += shock
        if mod(elapsed, 60) == 0
            n = div(elapsed, 60)
            session = cld(n, FACTS_MINUTES)
            minute = mod1(n, FACTS_MINUTES)
            push!(rows, (; session, minute, step = t, price = step.price, dealer_log_shock = minute_shock))
            minute_shock = 0.0
            if minute == FACTS_MINUTES
                println(label, " completed session ", session, " of ", FACTS_SESSIONS)
                flush(stdout)
            end
        end
    end
    return DataFrame(rows)
end

"""
    neutralfacts(graph, seed) -> Nothing

Compute the study's price growth rate statistics at one and ten minutes, using within-session
growth rates as in the saved SPY benchmark. Evaluate the same dealer shocks in isolation.

### Arguments
- `graph`, `seed`: graph type and market seed.

### Returns
- `nothing`. Saves simulated minute closes, statistics and the autocorrelation curves for this market.

### Example
`neutralfacts("grid", 11)`

### Throws
An assertion fails on incomplete or misplaced minute closes.
"""
function neutralfacts(graph, seed)::Nothing
    checkthreads()
    folder = joinpath(FACTS_FOLDER, string(graph, "-", seed))
    mkpath(folder)
    path = joinpath(folder, "minutes.csv")
    if !isfile(path)
        data = neutralminutes(graph, seed)
        CSV.write(path * ".partial", data)
        mv(path * ".partial", path)
    end
    data = CSV.read(path, DataFrame)
    @assert nrow(data) == FACTS_SESSIONS * FACTS_MINUTES
    @assert data.step == range(FACTS_PREFIX + 60; step = 60, length = nrow(data))
    days = Vector{Vector{Float64}}()
    shocks = Vector{Vector{Float64}}()
    for j in 1:FACTS_SESSIONS
        day = data[data.session .== j, :]
        @assert day.minute == 1:FACTS_MINUTES
        push!(days, growthrates(day.price))
        # The first minute close has no previous close inside the session.
        push!(shocks, day.dealer_log_shock[2:end])
    end
    rows = NamedTuple[]
    curves = DataFrame[]
    for (label, sample) in (("market", days), ("dealer", shocks))
        for block in (1, 10)
            facts = stylizedfacts(sample; block = block)
            push!(rows, merge((graph = graph, seed = seed), factsrow(label, block, facts)))
        end
        # An autocorrelation pair must have both endpoints in the same session.
        curve = acftable(sample; lags = 1:100)
        curve.label .= label
        push!(curves, curve)
    end
    CSV.write(joinpath(folder, "facts.csv"), DataFrame(rows))
    CSV.write(joinpath(folder, "acf.csv"), vcat(curves...))
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    neutralfacts(ARGS[1], parse(Int, ARGS[2]))
end
