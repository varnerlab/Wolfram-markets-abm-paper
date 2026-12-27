# Compare both phases of every skipped listener transition against the actual original draw.
include("library-kernel.jl")

# Verify the full recorded history using the original random streams.
function verify_kernel(c)
    old = CSV.read(c.output,DataFrame;ntasks=1)
    trial = quick_history(c;replay=true,check=true)
    @assert size(trial)==(2340,26) && isequal(old,trial)
    return score(observations(trial.price,1),REFERENCE).accepted
end

# Check the earlier software test and the new public starts at a production population.
if abspath(PROGRAM_FILE)==@__FILE__
    folder = only(ARGS)

    # Start at 512 seats so that every omitted listener can be checked at every step.
    if folder=="test"
        trials = CSV.read(joinpath(TRIALS,"runs","check-512","attempts.csv"),DataFrame;ntasks=1,stringtype=String)
        hits = parallel(verify_kernel,NamedTuple.(eachrow(trials)),Threads.nthreads())
        @assert hits==trials.accepted
        println("Replay verified $(length(hits)) full histories of 26 fields. Passes ",count(identity,hits))
    else
        plan = CSV.read(joinpath(LIBRARY,"runs",folder,"plan.csv"),DataFrame;ntasks=1,stringtype=String)
        cases = [NamedTuple(plan[i,:]) for i in 1:4]
        parallel(c->quick_history(c;check=true) |> nrow,cases,Threads.nthreads())
        println("Checked complete active sets, queues and balances in four new trials at ",first(plan.population))
    end
end
