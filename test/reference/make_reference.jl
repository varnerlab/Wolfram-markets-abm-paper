# ------------------------------------------------------------------------------------------------ #
# make_reference.jl
#
# Writes the reference runs that test/test_reference.jl compares against. For each case of
# referencecases() in test/helpers.jl, the script runs the market and saves the record, the
# leavers, and the snapshots in the folder test/reference/<name>/. The script was run once, at
# commit c329038, before any change to src/. Running it again replaces the reference with the
# values of the code at hand. Run from the repository root with
#
#   julia --project=. --startup-file=no test/reference/make_reference.jl
#
# Functions:
#
#   main()   runs each reference case and saves its run
# ------------------------------------------------------------------------------------------------ #

using SocialGraphMarkets, Test, Random

include(joinpath(@__DIR__, "..", "helpers.jl"))

"""
    main() -> Nothing

Run each reference case of `referencecases()` and save its run in the folder `test/reference/<name>/`.

### Arguments
None.

### Returns
- `nothing`.

### Example
```julia
main()
```
"""
function main()::Nothing

    # run each case, and save the run in the folder of the case -
    for case in referencecases()
        folder = joinpath(@__DIR__, case.name)
        saverun(folder, referencerun(case))
        println("saved ", case.name, " in ", folder)
    end
    return nothing
end

main()
