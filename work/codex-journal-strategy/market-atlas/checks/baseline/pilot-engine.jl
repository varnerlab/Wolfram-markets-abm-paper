# Reuse the market, order routing and seven checks from the balanced baseline.
include("library-generate.jl")
const PILOT_DIR = mkpath(joinpath(LIBRARY,"pilot"))
const CONDITIONS = (("base","reverse",0.375),("choice","reference",0.375),
    ("wide","reverse",0.625),("both","reference",0.625))

# Match one policy and dealer width to its original identifier in the study grid.
function pilot_case(c,condition)
    label,reset,width = condition
    config = only(k.config for k in PRIOR_GRID if k.graph==c.graph && k.social==c.social &&
        k.reset==reset && k.width==width)
    group = label=="base" ? c.group : "pilot-$label-$(c.group)"
    return merge(c,(;config,reset,width,group))
end

# Apply the selected post-trade policy using the original settlement and observation functions.
function pilot_history(c;dense=false,check=false)
    @assert c.reset in ("reference","reverse") && c.fixed && c.delay==1 && c.population==2c.side^2
    env = environment(c,0)
    pilot = env.state.pilot
    check_inputs(pilot)
    target = c.reset=="reference" ? (0.5,0.5,0.0) : (0.0,1.0,0.0)
    @assert (pilot.after_fill.stay,pilot.after_fill.reverse,pilot.after_fill.neutral)==target

    # Assign identical listening seats and initial resources to every branch of a given seed.
    rng = Xoshiro(17_000_000+c.seed) # dedicated random stream for social access
    scratch = Engine.RouteScratch(c.side^2)
    fresh = sizehint!(NTuple{3,Int}[],c.population)
    areas = map(m->work_area(m,c.limit,rng),pilot.markets)
    step = (state,t,event;kwargs...)->size_step!(scratch,areas,fresh,state,t,event,Val(dense),check)
    return minutes(env,step)
end

# Compare all 26 minute columns with a dense calculation from both policies and both widths.
function test_pilot()
    validate_before_sampling()
    old = CSV.read(joinpath(TRIALS,"runs","check-512","attempts.csv"),DataFrame;ntasks=1,stringtype=String)
    cases = [pilot_case(NamedTuple(old[i,:]),branch) for (i,branch) in enumerate(CONDITIONS)]
    @assert length(unique(c.graph for c in cases))==4

    # The dense benchmark visits every seat, including those that cannot consult neighbors.
    function compare(c)
        env = environment(c,0)
        update!,counts = social_update(c,c.limit,env.start)
        reference = minutes(env,accelerated(c,update!))
        measured = pilot_history(c;dense=true,check=true)
        @assert size(reference)==(2340,26) && isequal(measured,reference)

        # Replay each archive with the draw order it used for news and incoming orders.
        if c.reset=="reverse" && c.width==0.375
            dense_archive = joinpath(TRIALS,"restricted","path-$(c.seed).csv.gz")
            saved = CSV.read(dense_archive,DataFrame;ntasks=1)
            @assert isequal(measured,saved[:,names(measured)])
            sparse = pilot_history(c;check=true)
            @assert isequal(sparse,CSV.read(c.output,DataFrame;ntasks=1))
        end
        return (;c.seed,c.graph,c.reset,c.width,verified=true)
    end
    results = DataFrame(parallel(compare,cases,min(Threads.nthreads(),length(cases))))
    save_table(joinpath(PILOT_DIR,"software.csv"),results)
    println("Verified all 26 columns for four dense 512-investor controls.")
end

# Keep validation cases outside the experimental population.
if abspath(PROGRAM_FILE)==@__FILE__
    test_pilot()
end
