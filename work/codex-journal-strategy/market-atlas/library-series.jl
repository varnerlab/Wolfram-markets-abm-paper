# Build a mixed-size collection from fresh, independently seeded six-session markets.
include("library-fill.jl")

# Allocate fixed blocks at all four populations before filling the remaining slots.
function build_series(goal)
    @assert goal>0
    validate_before_sampling()
    blocks = ((131072,1:2),(32768,1:2),(524288,1:1),(8192,1:5),(131072,3:7),
        (32768,3:6),(524288,2:2),(8192,6:10))

    # Resume saved attempts by population and batch number. No earlier hit is counted twice.
    for (n,ids) in blocks, b in ids
        batch(n,b,"base",standard_history)
    end

    # Favor the cheaper populations while continuing to add independent large markets.
    sizes = [8192,32768,8192,131072,8192,32768]
    complete = fill_library(goal,60,sizes)
    t,log = recorded_batches()
    println(library_rates(t,log))
    println("Library contains ",count(t.accepted)," passes in ",nrow(t)," attempts. Reached goal ",complete)
end

# All four sizes share the same seven checks and the same rules for a complete numerical pass.
if abspath(PROGRAM_FILE)==@__FILE__
    build_series(parse(Int,only(ARGS)))
end
