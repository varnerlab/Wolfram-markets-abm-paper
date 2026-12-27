# Prepare matched starts across listener counts and independent validation blocks.
include("size-run.jl")
const SEED_GRID = (screen=62_716_403,tune=91_203_003,validation=94_117_003,forecast=97_811_003)
const BASE = planned(512,:fixed)[1:4]

# Hold the graph, policy, dealer and public draws fixed within a block and change only the requested inputs.
function cases_for(block,n,k;inventory=2000,width=0.375,count=8,from=1)
    side = isqrt(n÷2)
    @assert 2side^2==n && iseven(k) && 0<=k<=n
    rows = NamedTuple[]

    # Keep each group of four starts balanced across policy and graph combinations.
    for j in from:from+count-1
        initial = BASE[mod1(j,4)]
        seed = SEED_GRID[block]+4*(j-1)
        push!(rows,merge(initial,(;group=string(block),seed,side,population=n,inventory,width,
            file="unused",limit=k,fixed=true,case_index=j)))
    end
    return rows
end

# Keep raw paths separate by all variable factors.
function location(c)
    return joinpath(TRIALS,"paths","$(c.group)-$(c.population)-$(c.limit)-$(c.inventory)-$(c.width)")
end

# Recalculate every numerical decision, even for complete cached trajectories.
function calculate(c;check=false)
    folder = mkpath(location(c))
    file = joinpath(folder,"$(c.seed).csv.gz")
    started = time()

    # Record the entire six-session history before applying any filter.
    if !isfile(file)
        env = environment(c,0)
        path = minutes(env,efficient(c;check)(env))
        save_table(file,path)
    end
    t = CSV.read(file,DataFrame;ntasks=1)
    @assert t.minute==1:2340 && all(>(0),t.price) && all(isfinite,t.price)
    o = observations(t.price,1)
    s = score(o,REFERENCE)
    @assert s.accepted==all(x->s[x]<=1,RATIOS)
    late = mean(o.absolute[10:50])
    sd = 100std(diff(log.(reshape(t.price,390,6));dims=1);corrected=false) # percent per minute
    @printf("Done N=%d K=%d seed=%d pass=%s D=%.3f late=%.4f seconds=%.1f\n",
        c.population,c.limit,c.seed,s.accepted,s.D,late,time()-started)
    flush(stdout)
    return (;c...,output=file,s...,late,sd,covered=last(t.covered),empty_minutes=count(iszero,t.purchases.+t.sales))
end

# Balance unequal run times across workers while retaining the original list order.
function run_grid(name,cases;check=false)
    folder = mkpath(joinpath(TRIALS,"runs",name))
    plan = DataFrame(cases)
    file = joinpath(folder,"plan.csv")
    @assert allunique(plan,[:group,:seed,:limit,:population,:inventory,:width])

    # Disallow silent changes to a saved design.
    if isfile(file)
        @assert isequal(plan,CSV.read(file,DataFrame;ntasks=1))
    else
        save_table(file,plan)
    end
    rows = Vector{NamedTuple}(undef,length(cases))

    # Each independent simulation owns its own random streams and output path.
    Threads.@threads :greedy for j in eachindex(cases)
        rows[j] = calculate(cases[j];check)
    end
    result = DataFrame(rows)
    save_table(joinpath(folder,"attempts.csv"),result)
    println(name," passes ",count(result.accepted)," of ",nrow(result))
    flush(stdout)
end

# Reuse the public starts of the original large-market comparison for the exploratory grid.
if abspath(PROGRAM_FILE)==@__FILE__
    @assert occursin("All 26 columns identical",read(joinpath(TRIALS,"replay.log"),String))
    mode = only(ARGS)
    @assert mode in ("screen","smaller","test")

    # The full and 8,192-listener endpoints are run on the same engine as the interior grid.
    if mode=="screen"
        for k in (16384,32768,4096,8192,65536,131072)
            run_grid("scan-131072-$k",cases_for(:screen,131072,k))
        end
    elseif mode=="smaller"

        # Reserve the largest size for the prediction test.
        for n in (8192,32768), k in (n÷32,n÷16,n÷8,n÷4,n÷2,n)
            run_grid("scan-$n-$k",cases_for(:screen,n,k))
        end
    else
        run_grid("check-512",cases_for(:screen,512,128);check=true)
    end
end
