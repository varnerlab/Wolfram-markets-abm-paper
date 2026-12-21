# Bootstrap the ordinary-trading half-lives by resampling whole training markets.
# Writes analysis/mode-uncertainty.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "GrowthFacts.jl"))
include(joinpath(@__DIR__, "ModeFits.jl"))

"""
    modeuncertainty()

Estimate each policy's half-life, the differences between policies and their 95% intervals.
"""
function modeuncertainty()

    protocol = readprotocol()
    cut = protocol["forecasts"]["volume_cut"]
    weights = trainingweights()

    # Count the transitions of every market once. Every draw reuses the same counts.
    fits = Dict{String,Float64}()
    samples = Dict{String,Vector{Float64}}()
    for policy in POLICIES
        counts = marketcounts(policy, cut)
        fits[policy] = halflifefromcounts(vec(sum(counts; dims=1)))
        @assert isapprox(fits[policy], protocol["forecasts"][policy]["mode"]["half_life"]; rtol=1e-12)
        samples[policy] = halflifedraws(counts, weights)
        println(policy, ": half-life ", round(fits[policy]; digits=2), " min, unavailable draws ",
                count(isnan, samples[policy]))
    end

    # Differences between policies use the same draws.
    keys_in_order = collect(POLICIES)
    for (a, b) in (("reverse", "neutral"), ("reference", "neutral"), ("reverse", "reference"))
        fits["$a-$b"] = fits[a] - fits[b]
        samples["$a-$b"] = samples[a] .- samples[b]
        push!(keys_in_order, "$a-$b")
    end

    result = DataFrame()
    for key in keys_in_order
        valid = filter(isfinite, samples[key])
        push!(result, (policy=key, minutes=fits[key], low=quantile(valid, 0.025), high=quantile(valid, 0.975),
                       available=length(valid), positive_fraction=mean(valid .> 0)))
    end
    show(result; allrows=true)
    println()
    writetable(joinpath(ANALYSIS_DIR, "mode-uncertainty.csv"), result)
    return result
end

modeuncertainty()
