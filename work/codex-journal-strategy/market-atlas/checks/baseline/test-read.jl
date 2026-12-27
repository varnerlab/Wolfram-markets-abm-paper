# Test the example from the portable guide at the release location.
cd("Baseline-Markets")
using CSV, DataFrames # read the index and compressed minute files
using Random # reproducible sampling without replacement

# Select the desired population and count the distinct qualifying starts.
index = CSV.read("markets.csv", DataFrame)
pool = filter(:population => ==(131072), index)
@assert allunique(pool.seed) && !isempty(pool)

# Draw a random subset without replacement and load its six-session histories.
order = randperm(Xoshiro(20261225), nrow(pool))
selected = pool[order[1:min(10, end)], :]
markets = [CSV.read(path, DataFrame) for path in selected.path]

# Verify that each sampled history has all six complete sessions.
@assert length(markets)==10 && allunique(selected.seed)
@assert all(t->nrow(t)==2340 && count(ismissing,t.g_per_minute)==6,markets)
println("Loaded ten distinct markets from the guide.")
