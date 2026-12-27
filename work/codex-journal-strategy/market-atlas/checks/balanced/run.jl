# Fill the missing cells of the 400-market sample without changing the baseline study.
include("library-generate.jl")
using Dates # record batch completion times

# Read outcome masks as strings so that a failed first check keeps its leading zero.
function read_outcomes(file)
    return CSV.read(file,DataFrame;ntasks=1,stringtype=String,types=Dict(:mask=>String))
end

# Use every eligible baseline, then fill available slots in order of the earlier starts.
function initial_pool()
    index = read_outcomes(joinpath(LIBRARY,"source","qualifying-markets.csv"))
    @assert nrow(index)==362 && all(index.accepted) && all(==("1111111"),index.mask)
    @assert allunique(index.seed) && allunique(index.price_digest) && all(isfile,index.path)
    approved = vcat([CSV.read(joinpath(d,"reviewed.csv"),DataFrame;ntasks=1) for d in unique(index.collection)]...)
    @assert all(approved.visible) && nrow(innerjoin(index,approved;on=[:seed,:price_digest]))==362
    sort!(index,[:population,:config,:collection,:case_index])
    pool = combine(g->first(g,min(nrow(g),25)),groupby(index,[:population,:config]))
    @assert nrow(pool)==344 && count(==("Baseline-Markets"),pool.collection)==253
    return pool
end

# Compute the remaining number in each combination from the saved ledger.
function quotas(pool,results)
    rows = NamedTuple[]

    # Each network always has its preassigned social bias and access level.
    for n in reverse(POPS), (i,c) in enumerate(BASE)
        prior = count(r->r.population==n && r.config==c.config,eachrow(pool))
        subset = filter(r->r.population==n && r.config==c.config,results)
        fresh = count(subset.accepted)
        needed = max(0,25-prior-fresh)
        push!(rows,(;population=n,config=c.config,graph=c.graph,social=c.social,i,prior,
            attempts=nrow(subset),fresh,needed))
    end
    return DataFrame(rows)
end

# Schedule a batch of eight starts at one size, favoring settings with more remaining slots.
function allocate(q,b)
    n = first(q.population)
    q = filter(:population=> ==(n),q)
    planned = zeros(Int,nrow(q))
    rows = NamedTuple[]
    tag = "fill-"*lpad(b,5,'0')

    # Assign deterministic slots whose seeds do not depend on the thread or finishing time.
    for j in 1:8
        k = argmax(q.needed./(planned.+1))
        r = q[k,:]
        planned[k] += 1
        slot = 4*(r.attempts+planned[k]-1)+r.i # interleave the four original settings
        block = library_plan(n,cld(slot,PER_BATCH),"base")
        c = NamedTuple(block[mod1(slot,PER_BATCH),:])
        @assert c.config==r.config && c.graph==r.graph && c.social==r.social && c.case_index==slot
        push!(rows,merge(c,(;group=tag)))
    end
    return DataFrame(rows)
end

# Check every planned assignment on a restart and keep every attempted path, even surplus passes.
function simulate_block(plan)
    folder = mkpath(joinpath(LIBRARY,"runs",first(plan.group)))
    design = joinpath(folder,"plan.csv")
    ledger = joinpath(folder,"attempts.csv")

    # Validate the plan before reusing a cached history for any condition.
    if isfile(design)
        @assert isequal(plan,CSV.read(design,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(design,plan)
    end

    # Commit a completed batch in assignment order, irrespective of computation time.
    if !isfile(ledger)
        data = Vector{NamedTuple}(undef,nrow(plan))

        # The original open market uses a full warm-up and six measured sessions per start.
        Threads.@threads :greedy for i in 1:nrow(plan)
            data[i] = generate_one(NamedTuple(plan[i,:]),standard_history)
        end
        save_table(ledger,DataFrame(data))
    end
    t = read_outcomes(ledger)
    @assert isequal(plan,t[:,names(plan)]) && all(isfile,t.output)
    @assert all(r->r.accepted==(r.mask=="1111111")==iszero(r.failures),eachrow(t))
    return t
end

# Stop when every cell has enough numerical passes. Surplus passes are retained for the audit.
function fill_cells()
    validate_before_sampling()
    pool = initial_pool()
    old = vcat([CSV.read(joinpath(d,"attempts.csv"),DataFrame;ntasks=1,select=[:seed]).seed for d in unique(pool.collection)]...)
    @assert length(old)==2912 && allunique(old)
    save_table(joinpath(LIBRARY,"prior.csv"),pool)
    outcomes = DataFrame(population=Int[],config=Int[],accepted=Bool[],seed=Int[])

    # Checkpoint each small group so the run can restart from the same assignments.
    for b in 1:10000
        q = quotas(pool,outcomes)
        save_table(joinpath(LIBRARY,"progress.csv"),q)
        println(now(),"   Attempts ",nrow(outcomes),"   Passes ",count(outcomes.accepted),"   Still needed ",sum(q.needed))
        flush(stdout)
        sum(q.needed)==0 && return
        plan = allocate(filter(:needed=> >(0),q),b)
        @assert allunique(plan.seed) && isempty(intersect(outcomes.seed,plan.seed))
        @assert all(s->minimum(abs.(old.-s))>=25_000_000,plan.seed)
        block = simulate_block(plan)
        outcomes = isempty(outcomes) ? block : vcat(outcomes,block)
        save_table(joinpath(LIBRARY,"attempts.csv"),outcomes)
    end
    error("Incomplete collection. Review the checkpoint.")
end

# Launch only the supplemental experiment.
if abspath(PROGRAM_FILE)==@__FILE__
    fill_cells()
end
