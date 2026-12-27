# Run the exact data-guide example from the portable collection.
cd("Markets-400")
using CSV, DataFrames # read the index and the compressed minute files

# Select 25 distinct starts with the same population and network.
index = CSV.read("markets.csv", DataFrame; types=Dict(:mask=>String))
group = filter(r -> r.population == 524288 && r.graph == "random", index)
@assert nrow(group) == 25 && allunique(group.seed) && all(group.accepted)

# Load the first market and check the six session boundaries.
data = CSV.read(first(group.path), DataFrame)
@assert nrow(data) == 2340 && findall(ismissing, data.g_per_minute) == collect(1:390:2340)
growth = reshape(collect(skipmissing(data.g_per_minute)), 389, 6) # one session per column

# Check every combination offered in the reader.
@assert size(growth)==(389,6)
for subgroup in groupby(index,[:population,:graph])
    @assert nrow(subgroup)==25 && allunique(subgroup.seed) && all(subgroup.accepted)
    @assert all(isfile,subgroup.path)
end
println("Read the data-guide example and verified the 16 groups.")
