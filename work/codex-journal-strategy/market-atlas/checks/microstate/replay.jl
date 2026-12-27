# Recover the complete state after the first measured minute, including the sparse update buffers.
include("source/size-run.jl")
const OUT = "checks/microstate"
const ARCHIVE_DIR = "Markets-400"

# Select the first catalog entry per network without inspecting later outcomes.
function audit_cases()
    rows = CSV.read(joinpath(ARCHIVE_DIR,"markets-8192.csv"),DataFrame;ntasks=1,stringtype=String)
    @assert nrow(rows)==100 && all(rows.population.==8192) && all(rows.accepted)
    cases = [merge(NamedTuple(first(eachrow(g))),(;side=64,delay=1,fixed=true)) for g in groupby(rows,:graph)]
    @assert length(cases)==4 && all(c->c.limit==5792 && c.collection=="Baseline-Markets",cases)
    return cases
end

# Capture all aliases together so the two exchanges continue to see the same public inputs.
function reproduce(c)
    data = CSV.read(joinpath(ARCHIVE_DIR,c.path),DataFrame;ntasks=1)
    env = environment(c,0)
    check_inputs(env.state.pilot)
    generator = Xoshiro(17_000_000+c.seed) # reproduce the lottery for permanent listening seats
    areas = map(m->work_area(m,c.limit,generator),env.state.pilot.markets)
    w = Engine.RouteScratch(c.side^2)
    fresh = sizehint!(NTuple{3,Int}[],c.population)
    advance = (state,t,event)->size_step!(w,areas,fresh,state,t,event,Val(false),false)
    saved = Ref{Any}()
    stop = env.start+60 # the first measured close follows 60 one-second updates

    # Copy once after settlement and before advancing the original history.
    function observe(state,t,event;kwargs...)
        step = advance(state,t,event)

        # Capture the simulator state without altering the main run.
        if t==stop
            saved[] = deepcopy((;env,areas,w,fresh,t,price=data.price[1]))
        end
        return step
    end
    original = minutes(env,observe)
    @assert size(original)==(2340,26) && isequal(original,data[:,names(original)])
    scored = score(observations(original.price,1),REFERENCE)
    @assert scored.accepted && isapprox(scored.excess_kurtosis,c.excess_kurtosis;atol=1e-10)
    x = saved[]
    @assert x.env.state.readers.scores===x.env.event.second_reader.scores
    @assert all(m->m.steps==stop,x.env.state.pilot.markets)
    println("Matched all 26 original columns for ",c.graph," start ",c.seed)
    return x,data
end

# Confirm the recovery procedure before running any interventions on copies.
if abspath(PROGRAM_FILE)==@__FILE__
    x,data = reproduce(first(audit_cases()))
    @assert sum(length(v.people) for v in x.areas)==5792
    println("Saved second ",x.t,". Reference excess kurtosis ",x.env.c.excess_kurtosis)
end
