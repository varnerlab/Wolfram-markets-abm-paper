# Use common graph, public and private random streams within a start.
include("library-generate.jl")

# Each start is used on one graph. Reflection permutes the policy drawn with negative coupling.
function design_row(i,j,k)
    b = BASE[mod1(i,4)]
    seed = 400_000_000_003+100_000_007*i # disjoint from the completed library
    arm = j==0 ? "neutral" : j>0 ? "following" : "contrarian"
    group = "k$k-$arm"
    spec = only(filter(p->p.graph==b.graph && p.social==j && p.reset=="reverse" && p.width==0.375,PRIOR_GRID))
    return merge(b,(;group,seed,side=64,population=8192,limit=k,fixed=true,file="unused",
        case_index=i,config=spec.config,social=-abs(j),reflect=j>0,effective_J=j,arm))
end

# Keep first visits distinct from repeated queries even when the first use was before measurement.
function instrumented(c)
    counts = decision_counts()
    env = environment(c,0)
    t = minutes(env,efficient(c;counts)(env))
    @assert (sum(counts)==0)==(c.limit==0)
    cells = [(;h=FIELDS[h],bin=b-3,move=a-2,visit=v,period=p,n=counts[h,b,a,v,p])
        for h in 1:5 for b in (1,2,4,5) for a in 1:3 for v in 1:2 for p in 1:2]
    file = joinpath(library_folder(c),"$(c.seed)-decisions.csv")
    save_table(file,DataFrame(cells))
    return t
end

# Confirm that the measurement code leaves an existing contrarian history unchanged.
function replay()
    row = CSV.read("checks/size/runs/check-512/attempts.csv",DataFrame;ntasks=1,stringtype=String)[2,:]
    c = NamedTuple(row)
    counts = decision_counts()
    env = environment(c,0)
    t = minutes(env,efficient(c;counts)(env))
    @assert sum(counts)>0 && isequal(t,CSV.read(c.output,DataFrame;ntasks=1))
    println("Reproduced contrarian reference with decision measurements enabled.")
end

# Confirm that disabling the intervention replicates the observed first and repeat decisions.
function replay_pair(plan)

    # Check both policy orientations on the first start against their complete stored histories.
    for row in eachrow(plan[1:2,:])
        c = NamedTuple(row)
        path = joinpath("checks/entropy/paths",c.group,string(c.seed))
        saved = CSV.read(path*".csv.gz",DataFrame;ntasks=1)
        counts = decision_counts()
        env = environment(c,0)
        t = minutes(env,efficient(c;counts)(env))
        @assert isequal(t,saved)
        d = CSV.read(path*"-decisions.csv",DataFrame;ntasks=1)
        @assert all(r->r.n==counts[only(findall(==(r.h),FIELDS)),r.bin+3,r.move+2,r.visit,r.period],eachrow(d))
        println("Replay matched all actions by category and all minute outcomes for ",c.arm)
        flush(stdout)
    end
end

# Reuse the first four starts on each graph with both policy orientations.
function pilot()
    plan = CSV.read("checks/entropy/plan.csv",DataFrame;ntasks=1,stringtype=String)
    filter!(r->r.case_index<=16 && r.effective_J!=0,plan)
    @assert nrow(plan)==32 && all(nrow(g)==8 for g in groupby(plan,:graph))
    replay_pair(plan)
    plan.redraw .= true
    file = joinpath(LIBRARY,"plan.csv")

    # Block a change to the plan if any histories have already been generated.
    if isfile(file)
        @assert isequal(plan,CSV.read(file,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(file,plan)
    end
    rows = NamedTuple[]

    # Recompute the live market response, including entry and exit, in runs of eight histories.
    for block in Iterators.partition(collect(1:nrow(plan)),8)
        results = Vector{NamedTuple}(undef,length(block))

        # Give each worker its own random streams and account histories.
        Threads.@threads :greedy for u in eachindex(block)
            results[u] = generate_one(NamedTuple(plan[block[u],:]),instrumented)
        end
        append!(rows,results)
        save_table(joinpath(LIBRARY,"attempts.csv"),DataFrame(rows))
        println("Finished ",length(rows)," of ",nrow(plan)," histories")
        flush(stdout)
    end
    @assert isequal(DataFrame(rows)[:,names(plan)],plan)
end

# Run the matched comparison only when invoked directly.
if abspath(PROGRAM_FILE)==@__FILE__
    pilot()
end
