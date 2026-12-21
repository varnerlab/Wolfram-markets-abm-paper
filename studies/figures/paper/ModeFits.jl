# Price and volume states, 30-minute transition matrices and their slowest decay during ordinary trading.

const PRICE_CUTS = (0.75, 1.0, 1.25)  # price bands relative to the previous close
const VOLUME_WINDOW = 5               # volume is summed over the current and preceding four minutes
const TRANSITION_LAG = 30             # minutes between the two states of a transition

"""
    checkexposure(folder, graph, seed)

Read and check the ordinary-news response counts of one market before using its outcomes.
"""
function checkexposure(folder::AbstractString, graph::AbstractString, seed::Integer)

    x = first(eachrow(readtable(joinpath(folder, "exposure", "$graph-$seed.csv"))))
    @assert x.graph == graph && x.seed == seed && x.seconds == 57400
    for suffix in ("a", "b")
        actions = x[Symbol("actions_" * suffix)]
        eligible = x[Symbol("eligible_" * suffix)]
        expected = x[Symbol("expected_" * suffix)]
        contrarians = x[Symbol("contrarians_" * suffix)]
        @assert 0 < actions <= eligible <= x.seconds * 256
        @assert 0 < expected <= eligible / 60
        @assert 0 <= contrarians <= 256
    end
    return x
end

"""
    ordinaryhistories(folder, markets, days; facts=nothing) -> (prices, volumes)

Return one row per session of ordinary trading. Prices are minute closes from minute 5 on,
divided by the previous close. Volumes are the shares traded over the current and preceding four
minutes. When `facts` is a vector, the growth facts of each market are appended to it.
"""
function ordinaryhistories(folder::AbstractString, markets, days::Integer; facts=nothing)

    prices = Vector{Vector{Float64}}()
    volumes = Vector{Vector{Float64}}()
    for (graph, seed) in markets

        # Check the records and their exposure counts before reading any price.
        f = readtable(joinpath(folder, "$graph-$seed.csv.gz"))
        @assert all(f.arm .== "background") && all(f.seed .== seed) && all(f.graph .== graph)
        @assert length(unique(f.prior_close)) == 1 && all(f.price .> 0)
        @assert f.minute == 1:(days * MINUTES_PER_SESSION)
        audit = checkexposure(folder, graph, seed)
        @assert isapprox(audit.last_trade, f.prior_close[1])

        # Arrange the minutes as one row per session.
        close = permutedims(reshape(Float64.(f.price), MINUTES_PER_SESSION, days))
        shares = permutedims(reshape(Float64.(f.purchases .+ f.sales), MINUTES_PER_SESSION, days))

        # Scale each session by the close before it, and drop the first four minutes.
        for day in 1:days
            previous = day == 1 ? f.prior_close[1] : close[day-1, end]
            push!(prices, close[day, VOLUME_WINDOW:end] ./ previous)
            window = [sum(shares[day, t-VOLUME_WINDOW+1:t]) for t in VOLUME_WINDOW:MINUTES_PER_SESSION]
            push!(volumes, window)
        end
        if facts !== nothing
            push!(facts, (graph, seed, measurefacts(annualgrowth(close), shares[:, 2:end])))
        end
    end
    return permutedims(reduce(hcat, prices)), permutedims(reduce(hcat, volumes))
end

"""
    encodestates(prices, volumes, cut)

Number each minute's state from 0. The price band counts the cuts at or below the price. With a
volume cut, each band splits into lower (even code) and higher (odd code) recent volume.
"""
function encodestates(prices::AbstractMatrix, volumes, cut)

    bands = zeros(Int, size(prices))
    for k in eachindex(prices)
        bands[k] = count(<=(prices[k]), PRICE_CUTS)
    end
    if cut === nothing
        return bands
    end
    return 2 .* bands .+ Int.(volumes .> cut)
end

"""
    transitioncounts(states, nstates, lag) -> (matrix, departures)

Count transitions between states `lag` minutes apart within each session, and return the
row-normalized transition matrix and the number of departures from each state.
"""
function transitioncounts(states::AbstractMatrix, nstates::Integer, lag::Integer)

    counts = zeros(Int, nstates, nstates)
    for row in 1:size(states, 1)
        for t in 1:(size(states, 2) - lag)
            counts[states[row, t]+1, states[row, t+lag]+1] += 1
        end
    end
    departures = vec(sum(counts; dims=2))
    @assert all(departures .> 0)
    return counts ./ departures, departures
end

"""
    secondeigenvalue(matrix)

The eigenvalue with the second-largest magnitude, which sets the slowest decay of the chain.
"""
function secondeigenvalue(matrix::AbstractMatrix)

    values = eigvals(matrix)
    order = sortperm(abs.(values); rev=true)
    @assert isapprox(values[order[1]], 1; atol=1e-10)
    second = values[order[2]]
    @assert abs(imag(second)) < 1e-9 && 0 < real(second) < 1
    return real(second)
end

"""
    halflife(factor)

Minutes for the slow mode to halve, when it shrinks by `factor` every 30 minutes.
"""
halflife(factor::Real) = -TRANSITION_LAG * log(2) / log(factor)

"""
    fitmodel(prices, volumes, cut) -> NamedTuple

Fit the 30-minute transition matrix and project the mean price of each state onto the slow mode.
"""
function fitmodel(prices::AbstractMatrix, volumes::AbstractMatrix, cut)

    # Encode the states and count the transitions inside each session.
    nstates = cut === nothing ? 4 : 8
    states = encodestates(prices, volumes, cut)
    matrix, departures = transitioncounts(states, nstates, TRANSITION_LAG)
    @assert sum(departures) == (size(prices, 2) - TRANSITION_LAG) * size(prices, 1)

    # Order the eigenvalues by magnitude. The first is 1 and the second sets the decay.
    decomposition = eigen(matrix)
    order = sortperm(abs.(decomposition.values); rev=true)
    @assert isapprox(decomposition.values[order[1]], 1)
    value = decomposition.values[order[2]]
    @assert abs(imag(value)) < 1e-10 && 0 < real(value) < 1
    factor = real(value)

    # Weight each state's mean price by its departures and project it onto the constant and slow mode.
    starts = vec(permutedims(prices[:, 1:end-TRANSITION_LAG]))
    codes = vec(permutedims(states[:, 1:end-TRANSITION_LAG]))
    means = zeros(nstates)
    for k in eachindex(starts)
        means[codes[k]+1] += starts[k]
    end
    means ./= departures
    basis = hcat(ones(nstates), real.(decomposition.vectors[:, order[2]]))
    w = sqrt.(departures)
    projection = basis * ((basis .* w) \ (means .* w))
    r2 = 1 - sum(departures .* (projection .- means) .^ 2) / sum(departures .* (means .- mean(starts)) .^ 2)

    # The projected differences between states shrink by the factor every 30 minutes.
    for k in 1:4
        predicted = matrix^k * projection
        @assert isapprox(predicted .- predicted', factor^k .* (projection .- projection'); atol=1e-12)
    end
    return (; factor, half_life=halflife(factor), state_price_r2=r2, counts=departures, matrix)
end

"""
    trainingmarkets()

The 80 ordinary training markets: seeds 48001–48040 and 49001–49040, cycling through the four networks.
"""
function trainingmarkets()

    markets = Tuple{String,Int}[]
    for offset in (48001, 49001)
        for i in 0:39
            push!(markets, (GRAPHS[mod(i, 4)+1], offset + i))
        end
    end
    return markets
end

const TRAINING_BOOTSTRAP_SEED = 20261219

"""
    marketcounts(policy, cut) -> Matrix{Int}

Count the 30-minute transitions of each training market: one row per market and 64 columns,
column `8 * from + to + 1` for states numbered from 0.
"""
function marketcounts(policy::AbstractString, cut::Real)

    markets = trainingmarkets()
    p, v = ordinaryhistories(joinpath(STUDY_DIR, "training", policy), markets, 6)
    states = encodestates(p, v, cut)
    counts = zeros(Int, length(markets), 64)
    for row in 1:size(states, 1)
        market = div(row - 1, 6) + 1  # six sessions per market, in market order
        for t in 1:(size(states, 2) - TRANSITION_LAG)
            counts[market, 8 * states[row, t] + states[row, t+TRANSITION_LAG] + 1] += 1
        end
    end
    @assert all(sum(counts; dims=2) .== 6 * 356)
    return counts
end

"""
    halflifefromcounts(flatcounts)

Half-life in minutes of the transition matrix built from 64 pooled transition counts, or `NaN`
when some state has no departures.
"""
function halflifefromcounts(flatcounts::AbstractVector)

    matrix = zeros(8, 8)
    for from in 0:7
        for to in 0:7
            matrix[from+1, to+1] = flatcounts[8 * from + to + 1]
        end
    end
    departures = sum(matrix; dims=2)
    if any(departures .== 0)
        return NaN
    end
    return halflife(secondeigenvalue(matrix ./ departures))
end

"""
    trainingweights() -> Matrix{Float64}

Resampling counts for the 80 training markets. Each draw resamples the 10 markets of each
network within each of the two seed cohorts, keeping every market's six sessions together.
"""
function trainingweights()

    groups = String[]
    for (graph, seed) in trainingmarkets()
        push!(groups, "$(div(seed, 1000))-$graph")
    end
    return seedweights(groups, TRAINING_BOOTSTRAP_SEED)
end

"""
    halflifedraws(counts, weights) -> Vector{Float64}

The half-life in each resample of the training markets. A draw that loses every departure from
some state gets `NaN`, so it can be left out without inventing a transition row.
"""
function halflifedraws(counts::AbstractMatrix, weights::AbstractMatrix)

    pooled = weights * counts
    draws = zeros(size(pooled, 1))
    for d in 1:size(pooled, 1)
        draws[d] = halflifefromcounts(pooled[d, :])
    end
    return draws
end
