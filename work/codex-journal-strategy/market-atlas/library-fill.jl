# Extend the original seven-check sampler by complete balanced batches until a requested library size.
include("library-generate.jl")

# Read only finished batches and reject any unplanned seed, repeated slot or changed scoring decision.
function recorded_batches()
    root = mkpath(joinpath(LIBRARY,"runs"))
    tables = DataFrame[]
    timings = DataFrame[]

    # A missing attempts file marks an incomplete batch. Its plan determines the next restart.
    for name in sort(readdir(root))
        path = joinpath(root,name)
        isfile(joinpath(path,"attempts.csv")) || continue
        t = CSV.read(joinpath(path,"attempts.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
        timing = CSV.read(joinpath(path,"timing.csv"),DataFrame;ntasks=1)
        info = only(eachrow(timing))
        expected = library_plan(info.n,info.b,String(info.method))
        @assert name==info.tag==first(expected.group) && nrow(t)==info.attempts==PER_BATCH
        @assert isequal(expected,t[:,names(expected)]) && all(isfile,t.output)
        @assert info.passes==count(t.accepted) && info.reused==count(t.cached)
        @assert all(r->r.accepted==all(k->r[k]<=1,RATIOS)==iszero(r.failures),eachrow(t))
        push!(tables,t)
        push!(timings,timing)
    end

    # Allow the same generator to create the first batch in a clean working directory.
    if isempty(tables)
        return DataFrame(population=Int[],accepted=Bool[]),DataFrame(n=Int[],b=Int[])
    end
    results = vcat(tables...)
    schedule = vcat(timings...)
    @assert allunique(results.seed) && allunique(results.output) && allunique(schedule,[:n,:b])
    @assert isempty(intersect(results.seed,ARCHIVE.seed))
    return results,schedule
end

# Each snapshot reports the measured batch cost. Do not extrapolate from partially cached batches.
function library_rates(data,log)
    rows = NamedTuple[]

    # Keep the original total attempted, including every completed miss.
    for n in POPS
        t = filter(:population=> ==(n),data)
        nrow(t)>0 || continue
        durations = filter(:n=> ==(n),log)
        usable = filter(:reused=>iszero,durations)
        time = sum(usable.elapsed)
        passes = count(t.accepted)
        hourly = time>0 ? 3600sum(usable.passes)/time : missing # elapsed wall time at the listed worker count
        push!(rows,(;population=n,listeners=first(t.limit),attempts=nrow(t),passes,
            interval(passes,nrow(t))...,timed_batches=nrow(usable),wall_seconds=time,per_hour=hourly))
    end
    return DataFrame(rows)
end

# Fill one population or rotate among sizes. The target counts all previously completed passes in scope.
function fill_library(goal,max_batches,sizes)
    @assert goal>0 && max_batches>0 && !isempty(sizes) && all(in(POPS),sizes)
    validate_before_sampling()
    used = 0

    # Stop only between batches. This keeps all four graph and policy combinations equally represented.
    while true
        data,log = recorded_batches()
        qualified = count(r->r.accepted && r.population in sizes,eachrow(data))
        println("Progress ",qualified," / ",goal," selected across ",sizes,". Current library ",count(data.accepted))
        flush(stdout)
        qualified>=goal && return true
        used==max_batches && return false
        n = sizes[mod1(used+1,length(sizes))]
        occupied = Set(log.b[log.n.==n])
        b = first(j for j in 1:100000 if !(j in occupied))
        batch(n,b,"base",standard_history)
        used += 1
    end
end

# The first argument is the minimum total and the second is the maximum number of new batches.
if abspath(PROGRAM_FILE)==@__FILE__
    @assert length(ARGS)>=3
    reached = fill_library(parse(Int,ARGS[1]),parse(Int,ARGS[2]),parse.(Int,ARGS[3:end]))
    println(reached ? "Requested minimum reached." : "Batch limit reached before target.")
end
