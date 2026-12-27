# Load the study, the first CPU optimization and the timing harness in separate namespaces.
include("speed-engine.jl")
include("speed-cpu.jl")
Base.include(Engine,joinpath(@__DIR__,"warm-router.jl"))
using CSV, DataFrames, Printf # archived results and wall time summaries
const DAY_TWO_CLOSE = Engine.DAY_TWO_CLOSE
const SERIES = [:minute,:price,:purchases,:sales,:buys,:sells,:posted,:trading,:covered,:sell_moves,:buy_moves]
const RESULTS = "checks/throughput"

# Use the eight archived configurations in their original order on every backend.
function archived_jobs(population=8192)
    rows = CSV.read("checks/transfer/original$population.csv",DataFrame;ntasks=1,stringtype=String)
    @assert nrow(rows)==8 && allunique(rows.seed) && all(==(population),rows.population)
    return [NamedTuple(row[1:13]) for row in eachrow(rows)]
end

# Reserve one work area per simulation, including tasks that migrate between CPU workers.
function accelerated(c,update! = cpu_update!)
    @assert c.delay == 1 && c.population == 2*c.side^2
    w = Engine.RouteScratch(c.side^2)

    # Check the five-state model before the first fast update of a run or continuation.
    function advance!(state,t,event;max_news_probability)

        # Validate the model at the opening and again when measured trading starts.
        if t == 1 || t == DAY_TWO_CLOSE+1
            check_inputs(state.pilot)

            # Other exit rules and unbounded execution need the general study code.
            for m in state.pilot.markets
                @assert m.exitrule isa Engine.SocialGraphMarkets.ExitWhenEmpty
                @assert m.fill isa Engine.SocialGraphMarkets.LimitPriceFill && m.patience >= 1
            end
        end
        return Engine.fast_step!(update!,w,state,t,event;max_news_probability)
    end
    return advance!
end

# Split a fixed list across independent tasks, preserving input order in the output.
function parallel(f,jobs,workers)
    @assert 1 <= workers <= min(length(jobs),Threads.nthreads())
    results = Vector{Any}(undef,length(jobs))

    # Each task owns every market it starts until that market finishes.
    @sync for w in 1:workers
        Threads.@spawn begin

            # Give each worker a contiguous block of independent cases.
            start = fld((w-1)*length(jobs),workers)+1
            stop = fld(w*length(jobs),workers)

            # Save each completed path at its original position in the work list.
            for i in start:stop
                results[i] = f(jobs[i])
            end
        end
    end
    return results
end
