# ------------------------------------------------------------------------------------------------ #
# make_reference.jl
#
# Writes the reference runs that test/test_reference.jl compares against. For each case of
# referencecases() in test/helpers.jl, the script runs the market and saves the record, the
# leavers, the color counts, and the snapshots in the folder test/reference/<name>/. The first
# four cases were written with the code of commit c329038, the commit before the settings bins,
# reading, and fill. The fifth case, preferential-canceled, has orders that wait in a queue and
# are canceled after patience steps. Its market needs keywords of smallmarket(...) that the helpers
# of commit c329038 do not have, so this script wrote its folder. The run of the fifth case was
# checked against the code of commit c329038: a scratch script built the same market with the
# builders of that commit, in a copy of the commit exported with git archive to a folder outside
# the repository, and saved the run with saverun(...). The files record.csv and leavers.csv of the
# two runs are byte-identical, and the color counts and the snapshots of the two runs are equal
# when loaded. Running the script again replaces the reference with the values of the code at
# hand. Run from the repository root with
#
#   julia --project=. --startup-file=no test/reference/make_reference.jl
#
# Functions:
#
#   main()   runs each reference case and saves its run
# ------------------------------------------------------------------------------------------------ #

using SocialGraphMarkets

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

    # run each case, save the run in the folder of the case, and print the name of the case -
    for case in referencecases()
        folder = joinpath(@__DIR__, case.name)
        saverun(folder, referencerun(case))
        println("saved the reference case ", case.name)
    end
    return nothing
end

main()
