# Check every large change in activity directly from the stored minute ledger.
using CSV, DataFrames, Statistics
const DIR = "checks/entropy"
loadrows(name) = CSV.read(joinpath(DIR,name*".csv"),DataFrame;ntasks=1,stringtype=String)
a,b = loadrows("attempts"),loadrows("memory/attempts")
@assert nrow(a)==104 && nrow(b)==32
matched = filter(r->r.case_index<=16 && r.effective_J!=0,a)
@assert matched.seed==b.seed && matched.arm==b.arm && matched.graph==b.graph

# Check ledger balance, active seat counts and the one-fill-per-seat-per-second bound.
for row in Iterators.flatten((eachrow(a),eachrow(b)))
    t = CSV.read(row.output,DataFrame;ntasks=1)
    fills = t.purchases.+t.sales
    @assert all(t.trading.<=fills.<=60 .*t.trading) && all(t.trading.<=row.population)
    @assert fills==t.first_fills+t.rapid+t.later
    @assert mean(fills)==row.volume && mean(t.trading)==row.seats
    @assert all(abs.(t.purchases.-t.sales).<=fills)
end

# Verify public news timing and check each change before combining either sign.
for (u,v) in zip(eachrow(matched),eachrow(b))
    x,y = [CSV.read(c.output,DataFrame;ntasks=1) for c in (u,v)]
    @assert x.strong==y.strong && v.abs10<u.abs10 && v.volume>u.volume
    @assert v.d_abs10>1 && v.d_abs50>1 && v.d_absolute_curve>1
end
@assert count(matched.accepted)==6 && count(b.accepted)==0
println("Verified 136 histories and 32 matched differences. Activity ratio ",mean(b.volume)/mean(matched.volume))

# Identify any local result links broken during the report build.
s = read("POLICY-ENTROPY.html",String)
for hit in eachmatch(r"href=\"([^\"#]+)\"",s)
    @assert isfile(hit.captures[1])
end
println("All linked data and instructions are present.")
