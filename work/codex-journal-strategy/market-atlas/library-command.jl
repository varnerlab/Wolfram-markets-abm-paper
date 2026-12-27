# Generate to a total number of qualifying histories and refresh the portable files in one command.
include("library-export.jl")

# Use a caller-supplied ceiling on new batches so an unexpectedly low yield has a known cost.
function extend_catalog(args)
    @assert length(args)>=3 "Supply a target total, a batch limit and one or more populations."
    goal,max_batches = parse.(Int,args[1:2])
    requested = parse.(Int,args[3:end])
    reached = fill_library(goal,max_batches,requested)
    t,log = recorded_batches()
    qualified = count(r->r.population in requested && r.accepted,eachrow(t))
    println("Qualified in the requested populations ",qualified," of target ",goal)

    # Preserve every failure even when the first batch yields no qualifying histories.
    if any(t.accepted)
        export_library()
    else
        mkpath(COLLECTION)
        save_table(joinpath(COLLECTION,"attempts.csv"),select(t,PUBLIC_COLUMNS))
        save_table(joinpath(COLLECTION,"rates.csv"),library_rates(t,log))
    end
    println(reached ? "Requested minimum reached." : "Batch limit reached. The next run can resume.")
    return reached
end

# Signal a shortfall to unattended callers after saving the complete record.
if abspath(PROGRAM_FILE)==@__FILE__
    extend_catalog(ARGS) || exit(2)
end
