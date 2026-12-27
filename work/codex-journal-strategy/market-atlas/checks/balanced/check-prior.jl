# Recheck the prior portion of the sample and the reconstruction code while the new markets run.
include("policies.jl")
t = initial_pool()
@assert nrow(t)==344 && isequal(t,read_outcomes(joinpath(LIBRARY,"prior.csv")))
old = policy_index(t)
@assert all(old.accepted) && allunique(old.seed) && allunique(old.price_digest)
println("Verified all 344 prior assignments against the existing policy estimates.")
save_table(joinpath(LIBRARY,"prior-checked.csv"),old)
