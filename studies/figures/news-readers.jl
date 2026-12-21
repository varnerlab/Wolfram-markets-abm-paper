# Run with julia --project=studies -t 6 studies/figures/news-readers.jl
include(joinpath(@__DIR__, "after-fill-ladder.jl"))

mutable struct NewsReaders
    scores::Vector{Float64}
    entrant_chance::Vector{Float64}
    contrarians::BitVector
    moves::Vector{Int8}
    attention_rng::Xoshiro
    entry_rng::Xoshiro
    residents::Int
    minute_share::Vector{Float64}
end

"""
    newsreaders(seed, timing, mix; seats=48^2, sessions=FACTS_SESSIONS)

Generate a directionally unpredictable headline every second. A quiet or loud spell has a
geometric duration, averaging 90 or 30 minutes respectively. Its magnitude times the maximum reading
probability gives the chance of a direct response in an eligible second. New residents draw an interpretation once.

### Arguments
- `seed` pairs news, trader and dealer streams across markets.
- `timing` selects bursts, randomly scattered loud seconds, or no external news.
- `mix` selects a varying entrant probability or a constant 50% chance of a contrarian entrant.
- `seats` is the number of residents in the population receiving news.
- `sessions` is the number of full trading sessions generated after the initial prefix.

### Returns
News scores, entry probabilities and the state of each resident's news response.

### Example
`newsreaders(801, :bursts, :variable)`

### Throws
Unsupported controls fail the assertions.
"""
function newsreaders(seed, timing, mix; seats::Int=48^2, sessions::Int=FACTS_SESSIONS)

    # Allocate one interpretation and one attention decision per resident.
    @assert seats > 0 && sessions > 0
    @assert timing in (:bursts, :scattered, :off) && mix in (:variable, :half)
    nminutes = FACTS_MINUTES * sessions
    steps = FACTS_PREFIX + 60 * nminutes
    signs = rand(Xoshiro(410_000 + seed), (-1.0, 1.0), steps)
    intensity_rng = Xoshiro(420_000 + seed)
    mix_rng = Xoshiro(430_000 + seed)
    loud = rand(intensity_rng) < 0.25
    majority = rand(mix_rng, Bool)
    scores = zeros(steps)
    chances = zeros(steps)
    for t in eachindex(scores)
        scores[t] = signs[t] * (loud ? 0.75 : 0.01)
        chances[t] = majority ? 0.75 : 0.25
        if rand(intensity_rng) < 1 / (60 * (loud ? 30 : 90))
            loud = !loud
        end
        if rand(mix_rng) < 1 / (60 * 45)
            majority = !majority
        end
    end
    if timing == :scattered
        # Preserve every signed score and the sign of every second. Shuffle intensity within each sign.
        rng = Xoshiro(440_000 + seed)
        for period in (1:FACTS_PREFIX, (FACTS_PREFIX+1):steps), sign in (-1, 1)
            indices = [t for t in period if signs[t] == sign]
            scores[indices] = shuffle!(rng, scores[indices])
        end
    elseif timing == :off
        fill!(scores, 0.0)
    end
    if mix == :half
        fill!(chances, 0.5)
    end
    return NewsReaders(scores, chances, falses(seats), zeros(Int8,seats), Xoshiro(450_000 + seed),
        Xoshiro(460_000 + seed), 0, zeros(nminutes))
end

"""
    (readers::NewsReaders)(market, t; score=readers.scores[t], max_probability=1.0)

Assign each new resident its interpretation before it acts for the first time. A reader moves
toward the headline's side, or toward the opposite side if contrarian. Only interior traders
can use this signal. The independent attention draw for each seat is consumed on every step.

### Arguments
- `market` is the five-color pilot market and `t` is its current step.
- `score` is the signed news intensity between -1 and 1. The chance of a news move is
  `max_probability * abs(score)` per eligible second. A zero move leaves the trader's policy in control.

### Returns
The per-seat moves, and records the fraction of contrarian residents at each minute's last decision.

### Example
`readers(market, 10)`

### Throws
An ArgumentError indicates a probability outside [0, 1] or a score outside [-1, 1].
"""
function (readers::NewsReaders)(market, t; score=readers.scores[t], max_probability=1.0)

    # Scale the chance of reading the news independently of its direction.
    if !(0 <= max_probability <= 1 && -1 <= score <= 1)
        throw(ArgumentError("news probability must be in [0,1] and the news score in [-1,1]"))
    end
    chance = max_probability * abs(score)
    direction = Int8(sign(score))

    # Choose between the headline and the neighbor policy for each seat.
    for i in eachindex(readers.moves)

        # Assign a replacement its own interpretation before its first decision.
        if market.born[i] == t-1
            previous = readers.contrarians[i]
            current = rand(readers.entry_rng) < readers.entrant_chance[t]
            readers.contrarians[i] = current
            readers.residents += Int(current) - Int(previous)
        end
        move = Int8(0)

        # A zero signal leaves the eligible trader's ordinary policy in control.
        if rand(readers.attention_rng) < chance
            move = readers.contrarians[i] ? -direction : direction
        end
        readers.moves[i] = move
    end

    # Verify the number of contrarians at each recorded minute end.
    elapsed = t - FACTS_PREFIX
    if elapsed > 0 && rem(elapsed,60) == 0
        @assert readers.residents == count(readers.contrarians)
        readers.minute_share[div(elapsed,60)] = readers.residents / length(readers.moves)
    end
    return readers.moves
end

if abspath(PROGRAM_FILE) == @__FILE__
    conditions = [(:off, :variable), (:scattered, :variable), (:bursts, :half), (:bursts, :variable)]
    jobs = [(seed, timing, mix) for seed in 801:806 for (timing,mix) in conditions]
    results = Vector{NamedTuple}(undef, length(jobs))
    panels = Vector{DataFrame}(undef, length(jobs))
    previous = CSV.read(joinpath(@__DIR__, "results", "after-fill-ladder", "switch-capacity-arrival-markets.csv"), DataFrame)
    Threads.@threads for i in eachindex(jobs)
        seed, timing, mix = jobs[i]
        readers = newsreaders(seed, timing, mix)
        audit = NamedTuple[]
        m = afterfillpilot(:stay_or_flip, seed; flip_probability=0.5, limit_per_trader=1.0,
            headlines=readers, audit=audit)
        if timing == :off
            reference = only(eachrow(previous[previous.seed .== seed, :]))
            @assert all(m[key] == reference[key] for key in keys(m))
        end
        measured = @view readers.scores[FACTS_PREFIX+1:end]
        scores = reshape(measured, 60, :)
        panel = DataFrame(audit)[2:end,:]
        panel.intensity = vec(mean(abs, scores; dims=1))
        panel.news = vec(sum(scores; dims=1))
        panel.contrarian_share = readers.minute_share
        panel.timing .= String(timing)
        panel.mix .= String(mix)
        panel.seed .= seed
        panels[i] = panel
        results[i] = (; timing=String(timing), mix=String(mix), seed, m.vol1, m.signed1, m.abs1, m.abs10,
            m.abs50, m.tail5, m.fills_per_minute, contrarian_min=minimum(readers.minute_share),
            contrarian_max=maximum(readers.minute_share))
        println("Finished ", jobs[i])
        flush(stdout)
    end
    folder = joinpath(@__DIR__, "results", "news-readers")
    mkpath(folder)
    CSV.write(joinpath(folder, "by-seed.csv"), DataFrame(results))
    CSV.write(joinpath(folder, "minute-prices-and-news.csv"), reduce(vcat, panels))
end
