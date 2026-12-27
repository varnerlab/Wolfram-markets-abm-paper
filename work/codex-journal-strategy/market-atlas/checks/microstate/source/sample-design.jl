# Enumerate a uniform discrete prior and two disjoint sets of matched simulation starts.
using CSV, DataFrames, Random # retain design variables and fixed streams for the baseline draws
const FOLDER = "checks/sampling"
const DISCOVERY = collect(58700002:4:58700014)
const CONFIRM = collect(58800002:4:58800046)
const NETWORK = ["random","grid","smallworld","preferential"]
mkpath(FOLDER)

# Make the configuration numbers stable across runs and independent of any measured outcome.
function prior_design()
    rows = NamedTuple[]

    # Balance all four factors with equal prior probability.
    for graph in NETWORK, social in (-0.75,0.0,0.75), reset in ("reference","reverse"), width in (0.375,0.625)
        push!(rows,(;config=length(rows)+1,graph,social,reset,width))
    end
    @assert length(rows)==48 && length(unique(rows))==48
    return rows
end
const PRIOR_GRID = prior_design()
const ORIGINAL = only(filter(x->x.graph=="random" && x.social==0 && x.reset=="reverse" && x.width==0.625,PRIOR_GRID))

# Pair fresh seeds across settings. A random comparator can also be a selected setting.
function prior_draws()
    rng = Xoshiro(69134003)
    return Dict(s=>randperm(rng,48)[1:4] for s in CONFIRM)
end

# Retain one copy of each simulated history even when both policies for sampling request it.
record_file(config,seed) = joinpath(FOLDER,"market-$(config)-$(seed).csv.gz")

# Hold each selected network and social preference fixed while crossing the two remaining factors.
function matched_cells()
    top = CSV.read(joinpath(FOLDER,"selected.csv"),DataFrame)
    @assert all(==("reverse"),top.reset) && all(==(0.375),top.width) && Set(top.graph)==Set(NETWORK)
    cells = Dict{Tuple{String,Float64},Vector{Int}}()

    # Match by design attributes so a change in row order cannot change any contrast.
    for reset in ("reference","reverse"), width in (0.375,0.625)
        cells[(reset,width)] = [only(c.config for c in PRIOR_GRID if c.graph==r.graph &&
            c.social==r.social && c.reset==reset && c.width==width) for r in eachrow(top)]
    end
    @assert length(unique(reduce(vcat,values(cells))))==16
    return cells
end
