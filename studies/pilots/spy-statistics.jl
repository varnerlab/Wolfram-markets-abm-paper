# ------------------------------------------------------------------------------------------------ #
# spy-statistics.jl
#
# Computes the statistics of the one-minute growth rates of SPY, an exchange-traded fund that tracks
# the S&P 500 index, once, so that the pilots compare the growth rates of the simulated price with
# them without reading the SPY file again. A growth rate is the change in the logarithm of the price
# from one bar to the next bar of the same day, and a block of 10 minutes is the sum of 10 growth
# rates inside one day. The script writes two tables to `studies/pilots/results/`: `spy-facts.csv`, the
# statistics of the growth rates for blocks of 1 minute and of 10 minutes, and `spy-acf.csv`, the
# autocorrelations of the growth rates and of the absolute growth rates at lags 1 to 200.
#
# The file of one-minute bars is not part of this repository. Run the script from the repository
# root, with the path of the file in the environment variable `SPY_ONE_MINUTE_FILE`:
#
#   SPY_ONE_MINUTE_FILE=/path/to/SPY-OHLCV-1-min-2025-2026.jld2 julia --project=studies --startup-file=no studies/pilots/spy-statistics.jl
#
# Functions:
#
#   spytables(path)    the table of statistics and the table of autocorrelations of the SPY file
#   main()             writes the two tables to `studies/pilots/results/` and prints them
# ------------------------------------------------------------------------------------------------ #

# load the study code, unless the test runner has already loaded it -
if (isdefined(Main, :baselinesettings) == false)
    include(joinpath(@__DIR__, "..", "Include.jl"))
end

"""
    spytables(path::String) -> NamedTuple

Return the statistics and the autocorrelations of the one-minute growth rates of SPY, an exchange-traded fund that tracks the S&P 500 index.

### Arguments
- `path::String`: the path of the JLD2 file of one-minute bars that `spydays(...)` reads.

### Returns
- `NamedTuple`: the field `facts`, a `DataFrame` of two rows built with `factsrow("SPY", block, ...)`, one for blocks of 1 minute and one for blocks of 10 minutes; and the field `acf`, the `DataFrame` that `acftable(...)` returns for lags 1 to 200.

### Example
```julia
tables = spytables(ENV["SPY_ONE_MINUTE_FILE"]);
tables.facts.n   # the number of growth rates for blocks of 1 minute and of 10 minutes
```

### Throws
- `ArgumentError`: when `path` is empty or names no file, as `spydays(...)` throws.
- Every other error that `spydays(...)` throws when the file is not a JLD2 file of one-minute bars, for the reasons
  that the Throws section of `spydays(...)` gives.
"""
function spytables(path::String)::NamedTuple

    # read the growth rates of each day -
    days = spydays(path)

    # one row of statistics for blocks of 1 minute, and one for blocks of 10 minutes -
    row1 = factsrow("SPY", 1, stylizedfacts(days; block = 1))
    row10 = factsrow("SPY", 10, stylizedfacts(days; block = 10))

    return (facts = DataFrame([row1, row10]), acf = acftable(days))
end

"""
    main() -> Nothing

Compute the two SPY tables from the file named by the environment variable `SPY_ONE_MINUTE_FILE`, write them to `studies/pilots/results/`, and print them.

### Arguments
- None.

### Returns
- `Nothing`: the function writes `spy-facts.csv` and `spy-acf.csv`, and prints the table of statistics in full and the first 20 rows of the table of autocorrelations.

### Example
```julia
main()
```

### Throws
- `ArgumentError`: when the environment variable `SPY_ONE_MINUTE_FILE` is not set to the path of an existing file.
- Every other error that the function `spytables(...)` throws, for the reasons that the Throws section of
  `spytables(...)` gives.
"""
function main()::Nothing

    # the path of the file of one-minute bars; an empty value makes spydays(...) throw -
    path = get(ENV, "SPY_ONE_MINUTE_FILE", "")
    tables = spytables(path)

    # write the two tables -
    folder = joinpath(@__DIR__, "results")
    mkpath(folder)
    CSV.write(joinpath(folder, "spy-facts.csv"), tables.facts)
    CSV.write(joinpath(folder, "spy-acf.csv"), tables.acf)

    # print the table of statistics in full, and the first 20 autocorrelations -
    show(stdout, MIME("text/plain"), tables.facts; allcols = true)
    println()
    show(stdout, MIME("text/plain"), first(tables.acf, 20))
    println()

    return nothing
end

if (abspath(PROGRAM_FILE) == @__FILE__)
    main()
end
