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

# Save the design before simulating any arm. Resume only complete, previously stored paths.
function pilot()
    validate_before_sampling()
    replay()
    nulls = [design_row(i,j,0) for i in 33:36 for j in (-0.75,0.75)]
    cases = [design_row(i,j,5792) for i in 1:32 for j in (-0.75,0.75,0.0)]
    plan = DataFrame([nulls;cases])
    @assert allunique(plan,[:seed,:group]) && length(unique(plan.seed))==36
    file = joinpath(LIBRARY,"plan.csv")

    # Reject an accidental change to a previously used seed or intervention.
    if isfile(file)
        @assert isequal(plan,CSV.read(file,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(file,plan)
    end
    rows = NamedTuple[]

    # Check the negative control before starting any comparison with live signals.
    for block in (nulls,Iterators.partition(cases,12)...)
        results = Vector{NamedTuple}(undef,length(block))

        # Each worker owns an entire history. No worker touches another one's policies or random state.
        Threads.@threads :greedy for u in eachindex(block)
            results[u] = generate_one(block[u],instrumented)
        end
        append!(rows,results)
        save_table(joinpath(LIBRARY,"attempts.csv"),DataFrame(rows))

        # Test all saved minute columns, including prices, movements, fills, entries and order counts.
        if first(block).limit==0

            # Opposite columns become inaccessible when no seat observes the graph.
            for pair in Iterators.partition(results,2)
                a,b = pair
                @assert a.seed==b.seed && isequal(CSV.read(a.output,DataFrame;ntasks=1),CSV.read(b.output,DataFrame;ntasks=1))
            end
            println("PASS all four zero-access pairs were identical.")
        end
        println("Finished ",length(rows)," of ",nrow(plan)," histories")
        flush(stdout)
    end
    @assert isequal(DataFrame(rows)[:,names(plan)],plan)
end

# Start only when invoked as a script.
if abspath(PROGRAM_FILE)==@__FILE__
    pilot()
end
