# Vary the sources of visible colors only after the one-hour earnings release ends.
include(joinpath(@__DIR__, "weighted-earnings.jl"))

struct ColorSourceSampler
    pools::NTuple{2,Vector{Int}}
    streams::NTuple{2,Xoshiro}
end

"""
    colorsources(state, seed)

### Arguments
Use the two home populations and a market seed.

### Returns
One sampling pool and an independent random stream per exchange. Both news conditions
use the same source draws for a given seed.

### Example
Pass `colorsources` as the observer factory in the weighted earnings study.

### Throws
An exchange that exposes private intentions fails the visible-color check.
"""
function colorsources(state, seed)

    # A pool indexes the other seats, skipping the focal trader during each draw.
    a, b = state.pilot.markets
    @assert a.reading isa ReadColors && b.reading isa ReadColors
    pools = (collect(1:length(a.colors)-1), collect(1:length(b.colors)-1))
    return ColorSourceSampler(pools, (Xoshiro(2_000_000 + seed), Xoshiro(3_000_000 + seed)))
end

"""
    (sampler::ColorSourceSampler)(markets)

### Arguments
Pass the two home markets before a trading step.

### Returns
Replaces only the source IDs in the existing follow lists. A partial Fisher–Yates shuffle
draws distinct other traders uniformly for each seat. The pool remains a permutation
between draws, and each attention weight stays in its original slot.

### Example
Call `sampler(state.pilot.markets)` immediately before the normal market update.

### Throws
An invalid list length exceeds the available pool.
"""
function (sampler::ColorSourceSampler)(markets)

    # Each venue supplies visible colors only to traders at that venue.
    for (venue, market) in pairs(markets)
        pool = sampler.pools[venue]
        rng = sampler.streams[venue]

        # Sample the same number of sources that this seat followed before the fork.
        for (seat, sources) in pairs(market.graph.followed)

            # Move each uniformly selected candidate into the sampled prefix without replacement.
            for k in eachindex(sources)
                j = rand(rng, k:length(pool))
                pool[k], pool[j] = pool[j], pool[k]
                source = pool[k]
                sources[k] = source + Int(source >= seat) # skip the observer's own seat ID
            end
        end
    end
    return nothing
end

# Assign one network to each independent seed and follow three trading sessions from the release.
if abspath(PROGRAM_FILE) == @__FILE__
    seed_offset = 48000
    folder = joinpath(@__DIR__, "results", "observer-recovery", "julia-$(VERSION)")

    # The replication repeats the full comparison on independent seeds for the volume endpoints.
    if ARGS == ["replication"]
        seed_offset = 49000
        folder = joinpath(folder, "replication")
    elseif !isempty(ARGS)
        throw(ArgumentError("use no argument for the initial cohort or replication for the second cohort"))
    end
    markets = [(RECOVERY_GRAPHS[mod1(i, 4)], seed_offset+i) for i in 1:40]
    weightedearnings(; background_check=true, markets, sessions=3, cadence_output=folder, observer_factory=colorsources)
end
