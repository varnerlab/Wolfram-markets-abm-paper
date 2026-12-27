# Generate fresh markets at the four selected sizes, retaining every attempted history.
include("../../size-audit.jl")
const LIBRARY = "checks/baseline"
const POPS = (8192,32768,131072,524288)
const ACCESS = (5792,16384,16384,32770)
const PER_BATCH = 16
const ARCHIVE = CSV.read(joinpath(TRIALS,"histories.csv"),DataFrame;ntasks=1)

# Check the previously measured seven-test outcomes on a complete set of untouched reference histories.
function validate_before_sampling()
    old = filter(r->r.group=="validation",ARCHIVE)
    @assert nrow(old)==32 && count(old.accepted)==5
    @assert count(r->verify_trial(r).failures==0,eachrow(old))==5
    println("Verified 5 of 32 on the original validation histories.")
end

# Allocate a disjoint seed to each population, batch and position within the batch.
function library_plan(n,b,method)
    code = only(findall(==(n),POPS))
    @assert 1<=b<=100000 && method in ("base","quick")
    tag = "n$n-b"*lpad(b,5,'0')
    rows = NamedTuple[]

    # Rotate the four paired graph and policy settings, with four starts per combination.
    for i in 1:PER_BATCH
        slot = (b-1)*PER_BATCH+i
        ordinal = 4*(slot-1)+code # reserve four independent simulations per slot
        seed = 5_050_000_003+100_000_007*ordinal # shift 50 million from the exploratory seeds
        c = BASE[mod1(i,4)]
        row = merge(c,(;group=tag,seed,side=isqrt(n÷2),population=n,limit=ACCESS[code],
            fixed=true,file="unused",case_index=slot,method))
        push!(rows,row)
    end
    t = DataFrame(rows)
    @assert allunique(t.seed) && minimum(t.seed)>maximum(ARCHIVE.seed)
    @assert all(c->count(==(c.config),t.config)==4,BASE)
    return t
end

# Simulate every update, including the original warm-up and all six measured sessions.
function standard_history(c)
    env = environment(c,0)
    return minutes(env,efficient(c)(env))
end

# Keep raw paths separate by all variable factors.
function library_folder(c)
    return joinpath(LIBRARY,"paths",c.group)
end

# Recalculate every numerical decision, even for complete cached trajectories.
function generate_one(c,runner)
    folder = mkpath(library_folder(c))
    file = joinpath(folder,"$(c.seed).csv.gz")
    started = time()

    # Record the entire six-session history before applying any filter.
    cached = isfile(file)

    # Resume only a fully written history.
    if !cached
        path = runner(c)
        save_table(file,path)
    end
    t = CSV.read(file,DataFrame;ntasks=1)
    @assert t.minute==1:2340 && all(>(0),t.price) && all(isfinite,t.price)
    o = observations(t.price,1)
    s = score(o,REFERENCE)
    @assert s.accepted==all(x->s[x]<=1,RATIOS)
    late = mean(o.absolute[10:50])
    sd = 100std(diff(log.(reshape(t.price,390,6));dims=1);corrected=false) # percent per minute
    seconds = time()-started
    @printf("Done N=%d K=%d seed=%d pass=%s D=%.3f late=%.4f seconds=%.1f\n",
        c.population,c.limit,c.seed,s.accepted,s.D,late,seconds)
    flush(stdout)
    row = (;c...,output=file,s...,late,sd,covered=last(t.covered),empty_minutes=count(iszero,t.purchases.+t.sales))
    return (;row...,verify_trial(row)...,seconds,cached)
end

# Reuse only complete files belonging to an identical saved plan.
function batch(n,b,method,runner)
    plan = library_plan(n,b,method)
    tag = first(plan.group)
    folder = mkpath(joinpath(LIBRARY,"runs",tag))
    design = joinpath(folder,"plan.csv")
    completed = joinpath(folder,"attempts.csv")

    # Preserve the recorded method and seeds when restarting an interrupted job.
    if isfile(design)
        @assert isequal(plan,CSV.read(design,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(design,plan)
    end

    # A completed batch always stays in its original order.
    if isfile(completed)
        previous = CSV.read(completed,DataFrame;ntasks=1)
        @assert isequal(previous[:,names(plan)],plan) && all(isfile,previous.output)
        println("Already complete ",tag," passes=",count(previous.accepted))
        return
    end
    started = time()
    rows = Vector{NamedTuple}(undef,PER_BATCH)

    # Schedule entire markets independently and save each history before scoring.
    Threads.@threads :greedy for j in 1:PER_BATCH
        rows[j] = generate_one(NamedTuple(plan[j,:]),runner)
    end
    results = DataFrame(rows)
    elapsed = time()-started
    @assert all(results.accepted.==(results.failures.==0))
    logrow = (;tag,n,b,method,elapsed,workers=Threads.nthreads(),attempts=nrow(results),
        passes=count(results.accepted),reused=count(results.cached))
    save_table(joinpath(folder,"timing.csv"),DataFrame([logrow]))
    save_table(completed,results)
    println("Batch ",tag," passes=",logrow.passes,"/",PER_BATCH," wall=",round(elapsed;digits=2),"s")
    flush(stdout)
end

# Accept size, first batch and last batch in triples. Each triple is inclusive.
function produce(args,method,runner)
    @assert length(args)>0 && mod(length(args),3)==0
    validate_before_sampling()

    # Run one batch per checkpoint so completed work survives a restart.
    for request in Iterators.partition(args,3)
        n,lo,hi = parse.(Int,request)
        @assert n in POPS && 1<=lo<=hi<=100000

        # Each additional batch extends the same series using fresh seeds.
        for b in lo:hi
            batch(n,b,method,runner)
        end
    end
end

# Run the unmodified large-market sampler as a reference.
if abspath(PROGRAM_FILE)==@__FILE__
    produce(ARGS,"base",standard_history)
end
