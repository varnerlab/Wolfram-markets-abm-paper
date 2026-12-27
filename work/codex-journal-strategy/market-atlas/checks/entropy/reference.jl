# Recreate the archived clocks, decisions and diagnostics before the policy experiment.
include("library-generate.jl")
validate_before_sampling()
old = CSV.read("checks/size/runs/check-512/attempts.csv",DataFrame;ntasks=1,stringtype=String)
println("warm-up seconds ",DAY_TWO_CLOSE," news coefficient ",Engine.NEWS_BETA," inputs ",Engine.continuoussettings().settings)

# Replicate both the unbiased and contrarian reference paths, including every account counter.
for i in 1:2
    c = NamedTuple(old[i,:])
    env = environment(c,0)
    t = minutes(env,efficient(c;check=true)(env))
    @assert isequal(t,CSV.read(c.output,DataFrame;ntasks=1))
    @assert score(observations(t.price,1),REFERENCE).excess_kurtosis==c.excess_kurtosis
    println("Matched reference ",c.seed," excess kurtosis ",c.excess_kurtosis)
end
