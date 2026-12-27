# Assemble the fixed 26 December design before simulating any new outcomes.
include("library-export.jl")
using Dates # local time of each checkpoint

# Validate the whole design against the previous collection and the original studies.
function design_baselines()
    prior = CSV.read(joinpath(LIBRARY,"source","attempts.csv"),DataFrame;ntasks=1)
    @assert nrow(prior)==864 && count(prior.accepted)==109
    plan = vcat([library_plan(n,b,"base") for n in POPS for b in 1:32]...)
    @assert allunique(plan.seed) && nrow(plan)==2048 && allunique(plan,[:population,:case_index])
    @assert length(groupby(plan,[:population,:graph,:social]))==16
    @assert all(g->nrow(g)==128,groupby(plan,[:population,:graph,:social]))
    @assert minimum(diff(sort([prior.seed;plan.seed])))>=50_000_000
    @assert isempty(intersect(ARCHIVE.seed,plan.seed))
    @assert all(r->r.width==0.375 && r.inventory==2000 && r.budget==512 && r.reset=="reverse",eachrow(plan))

    # Keep the original design intact on every restart.
    path = joinpath(LIBRARY,"design.csv")
    if isfile(path)
        @assert isequal(plan,CSV.read(path,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(path,plan)
    end
    return plan
end

# Refresh derived tables only after complete, verified batches.
function checkpoint_baselines()
    t,log = recorded_batches()
    save_table(joinpath(LIBRARY,"progress.csv"),library_rates(t,log))
    save_table(joinpath(LIBRARY,"completed.csv"),select(t,PUBLIC_COLUMNS))
    println(now(),"  Baselines ",nrow(t)," / 2048, qualifying ",count(t.accepted))
    flush(stdout)
    return t
end

# Run the pilot baselines first, then cycle through sizes without adapting to outcomes.
function generate_baselines()
    validate_before_sampling()
    plan = design_baselines()
    println("Validated ",nrow(plan)," new independent starts across 16 settings.")
    flush(stdout)
    schedule = [(131072,b) for b in 1:4]
    append!(schedule,[(n,b) for b in 1:32 for n in (8192,32768,131072,524288) if n!=131072 || b>4])
    @assert length(schedule)==128 && allunique(schedule)

    # Reuse exact completed batches after an interruption and verify the final set of starts.
    for (n,b) in schedule
        batch(n,b,"base",standard_history)
        checkpoint_baselines()
    end
    data,log = recorded_batches()
    @assert nrow(log)==128 && nrow(data)==2048 && Set(data.seed)==Set(plan.seed)
    @assert isequal(sort(data[:,names(plan)],:seed),sort(plan,:seed))
    export_library()
    previous = CSV.read(joinpath(LIBRARY,"source","markets.csv"),DataFrame;ntasks=1)
    indexed = CSV.read(joinpath(COLLECTION,"markets.csv"),DataFrame;ntasks=1)
    @assert isempty(intersect(previous.price_digest,indexed.price_digest))
    @assert Set(indexed.seed)==Set(data.seed[data.accepted])
    write(joinpath(LIBRARY,"verified.txt"),"Verified 2048 fresh starts, 14336 decisions and $(nrow(indexed)) qualifying paths at $(now()).\n")
end

# Execute the baseline study only when this script is the entry point.
if abspath(PROGRAM_FILE)==@__FILE__
    generate_baselines()
end
