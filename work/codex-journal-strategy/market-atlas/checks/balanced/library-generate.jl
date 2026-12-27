# Generate fresh markets at the four selected sizes, retaining every attempted history.
include("../../size-audit.jl")
const LIBRARY = "checks/balanced"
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
        seed = 5_025_000_003+100_000_007*ordinal # separate starts by 25 million from both previous series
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
