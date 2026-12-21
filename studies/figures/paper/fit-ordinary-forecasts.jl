# Refit the ordinary-trading forecasts and check them against the coefficients the protocol froze.
# Writes analysis/growth-reference.csv with the growth facts of the 80 stay-or-reverse training markets.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "GrowthFacts.jl"))
include(joinpath(@__DIR__, "ModeFits.jl"))

"""
    checkfit(fit, saved)

Fail unless a refitted model reproduces the frozen counts, matrix and coefficients.
"""
function checkfit(fit, saved)

    @assert fit.counts == Int.(saved["counts"])
    for (i, row) in enumerate(saved["matrix"])
        @assert isapprox(fit.matrix[i, :], Float64.(row); rtol=0, atol=1e-15)
    end
    @assert isapprox(fit.factor, saved["factor"]; rtol=1e-12)
    @assert isapprox(fit.half_life, saved["half_life"]; rtol=1e-12)
    @assert isapprox(fit.state_price_r2, saved["state_price_r2"]; rtol=1e-10)
    return nothing
end

"""
    refit()

Fit the common rate from the ordinary-news markets and the policy rates from the training markets.
"""
function refit()

    protocol = readprotocol()
    saved = protocol["forecasts"]
    @assert isfile(joinpath(STUDY_DIR, "replay-verified.txt"))

    # The common rate uses one ordinary session from each of 160 markets and sets the volume cut.
    common_markets = Tuple{String,Int}[]
    for graph in GRAPHS
        for seed in 1701:1740
            push!(common_markets, (graph, seed))
        end
    end
    p, v = ordinaryhistories(joinpath(STUDY_DIR, "common", "wait-1"), common_markets, 1)
    cut = median(v)
    @assert cut == saved["volume_cut"]
    common = fitmodel(p, v, cut)
    checkfit(common, saved["common_fit"])
    @assert isapprox(common.factor, saved["common"]; rtol=1e-12)
    @assert collect(PRICE_CUTS) == Float64.(saved["price_cuts"]) && saved["lag"] == TRANSITION_LAG

    # Each policy has its own six-session training markets.
    facts = Any[]
    for policy in POLICIES
        folder = joinpath(STUDY_DIR, "training", policy)
        p, v = ordinaryhistories(folder, trainingmarkets(), 6; facts=(policy == "reference" ? facts : nothing))
        checkfit(fitmodel(p, v, cut), saved[policy]["mode"])
        checkfit(fitmodel(p, v, nothing), saved[policy]["price_only"])
        @printf("%-9s half-life %.4f min (matches the protocol)\n", policy, saved[policy]["mode"]["half_life"])
    end

    # Save the growth facts of the stay-or-reverse training markets.
    rows = DataFrame()
    for (graph, seed, measured) in facts
        row = Dict{Symbol,Any}(:graph => graph, :seed => seed)
        for (name, value) in measured
            row[Symbol(name)] = value
        end
        push!(rows, row; cols=:union)
    end
    names_in_order = vcat([:graph, :seed], [Symbol(first(pair)) for pair in facts[1][3]])
    select!(rows, names_in_order)
    rows.n = Int.(rows.n)
    writetable(joinpath(ANALYSIS_DIR, "growth-reference.csv"), rows)
    println("Refitted all forecasts; common rate ", saved["common"], ", volume cut ", cut)
    return rows
end

refit()
