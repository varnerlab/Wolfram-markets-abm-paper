# ------------------------------------------------------------------------------------------------ #
# Pilots.jl
#
# The helpers that every pilot script shares: the windows of a phase, the means and medians over a
# window, the growth rates of the price over a window, the checks that every pilot runs before it
# starts and before it reads a saved case, the text of a number in a case name or a file name, the
# words that a plot uses for a kind of social graph, and the lookup of a row of a summary table by
# the factors of its case, the settings that the pilot varies. A phase is a stretch of steps of one
# market in which every player who takes a seat enters with the same settings: the lean h, the
# conformity J, and the Hold preference μ of the entry mix, the distribution from which the player
# draws its policy; the chance q that the player is price-sensitive; and the starting cash and the
# starting shares of the player. A case is one named market run through a list of phases (see
# `studies/src/Runs.jl`). This file is included by `studies/Include.jl` after `Runs.jl`, because the
# function `checksavedcase(...)` converts the settings with the function `tabledict(...)` of
# `Runs.jl`.
#
# Functions:
#
#   lastpart(phaseend, steps, parts)    the steps of the last part of a phase
#   windowmean(values, window)          the mean of the values at the steps of a window
#   windowmedian(values, window)        the median of the values at the steps of a window
#   binsmean(bins, column, window)      the mean of a column of the bins table over a window
#   windowrates(price, window)          the growth rates of the price at the steps of a window
#   checkthreads()                      throws when Julia runs on more than 10 threads
#   issmoke(args)                       whether the command line asks for a smoke run
#   checksavedcase(loaded, case)        throws when a saved case does not match the case
#   numberlabel(x)                      the text of a number in a case name or a file name
#   graphwords(kind)                    the words that a plot uses for a kind of social graph
#   factorkey(values)                   the key of one combination of factors, with fixed types
#   factorindex(summary, columns)       the row of a summary table for each combination of factors
#   factorvalue(summary, index, key, column)   one value of a summary table, or missing
# ------------------------------------------------------------------------------------------------ #

"""
    lastpart(phaseend::Int64, steps::Int64, parts::Int64) -> UnitRange{Int64}

Return the steps of the last part of a phase, when the phase is cut into `parts` parts of equal length. The phase ends
at the step `phaseend` and has `steps` steps, and its last part is the steps `phaseend - max(1, div(steps, parts)) + 1`
to `phaseend`, so the last part holds at least the step `phaseend`. With `parts = 10`, the last part is the last tenth
of the phase.

### Arguments
- `phaseend::Int64`: the last step of the phase, as `phaseends(...)` returns it.
- `steps::Int64`: the number of steps of the phase.
- `parts::Int64`: the number of parts of the phase.

### Returns
- `UnitRange{Int64}`: the steps of the last part of the phase.

### Example
```julia
lastpart(20000, 10000, 10)   # 19001:20000
```
"""
function lastpart(phaseend::Int64, steps::Int64, parts::Int64)::UnitRange{Int64}

    # the number of steps of one part, and at least one step -
    width = max(1, div(steps, parts))

    return (phaseend - width + 1):phaseend
end

"""
    windowmean(values::AbstractVector{<:Real}, window::UnitRange{Int64}) -> Float64

Return the mean of the values at the steps of a window. Entry `k` of `values` belongs to step `k`, as in the record of a
run, whose row `k` is step `k`.

### Arguments
- `values::AbstractVector{<:Real}`: one value per step, for example the column `price` of the record.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Float64`: the mean of `values[window]`.

### Example
```julia
windowmean([1.0, 2.0, 3.0, 10.0], 2:3)   # 2.5
```

### Throws
- `BoundsError`: when a step of `window` lies outside `values`.
"""
function windowmean(values::AbstractVector{<:Real}, window::UnitRange{Int64})::Float64

    # the mean of the values at the steps of the window -
    return mean(values[window])
end

"""
    windowmedian(values::AbstractVector{<:Real}, window::UnitRange{Int64}) -> Float64

Return the median of the values at the steps of a window. Entry `k` of `values` belongs to step `k`, as in the record of
a run, whose row `k` is step `k`.

### Arguments
- `values::AbstractVector{<:Real}`: one value per step, for example the column `price` of the record.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Float64`: the median of `values[window]`.

### Example
```julia
windowmedian([1.0, 2.0, 3.0, 10.0], 2:4)   # 3.0
```

### Throws
- `BoundsError`: when a step of `window` lies outside `values`.
"""
function windowmedian(values::AbstractVector{<:Real}, window::UnitRange{Int64})::Float64

    # the median of the values at the steps of the window -
    return median(values[window])
end

"""
    binsmean(bins::DataFrame, column::Symbol, window::UnitRange{Int64}) -> Float64

Return the mean of one column of the bins table over the rows whose step lies in a window. The bins table of a case
holds one row at every step that is a multiple of the setting `binevery` of `runcases(...)` and one row at the last
step of each phase, with the share of social players at each of the bins from `-B` to `B`. A social player is a
player who reads the traders it follows, and its bin is the sum of the values that those traders show, scaled to
the range from `-B` to `B` and rounded to a whole number: their intentions (Buy 1, Hold 0, Sell -1) when intentions
are read, and their colors when colors are read. The column `nonzero` is the share of social players who read a bin
other than 0.

### Arguments
- `bins::DataFrame`: the bins table of a case, as `loadcase(...)` returns it.
- `column::Symbol`: the column, for example `:nonzero`.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Float64`: the mean of the column over the rows whose step lies in `window`.

### Example
```julia
bins = DataFrame(step = [100, 200, 300], nonzero = [0.1, 0.2, 0.4]);
binsmean(bins, :nonzero, 150:300)   # 0.3
```

### Throws
- `ArgumentError`: when no row of the bins table lies in `window`, or when the bins table has no column `column`.
"""
function binsmean(bins::DataFrame, column::Symbol, window::UnitRange{Int64})::Float64

    # the values of the column -
    values = bins[!, column]

    # add up the value of each row whose step lies in the window -
    total = 0.0
    rows = 0
    for k in 1:nrow(bins)
        if (bins.step[k] >= first(window) && bins.step[k] <= last(window))
            total += values[k]
            rows += 1
        end
    end

    # a window with no row has no mean -
    if (rows == 0)
        throw(ArgumentError("the bins table has no row in the steps $(window)"))
    end

    return total / rows
end

"""
    windowrates(price::AbstractVector{Float64}, window::UnitRange{Int64}) -> Vector{Float64}

Return the growth rates of the price at the steps of a window. The growth rate of step `k` is the change in the
logarithm of the price over step `k`, `log(price[k] / price[k - 1])`, and entry `k` of `price` belongs to step `k`, as
in the record of a run. The record holds no price before step 1, so the function gives step 1 no growth rate, and a
window that starts at step 1 starts its growth rates at step 2.

### Arguments
- `price::AbstractVector{Float64}`: one price per step, the column `price` of the record.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Vector{Float64}`: the growth rate of each step from `max(first(window), 2)` to `last(window)`, in the order of the
  steps; an empty vector when the window holds no step after step 1.

### Example
```julia
windowrates([100.0, 110.0, 99.0, 99.0], 3:4)   # [log(99.0 / 110.0), 0.0]
windowrates([100.0, 110.0, 99.0, 99.0], 1:2)   # [log(110.0 / 100.0)]
```

### Throws
- `BoundsError`: when a step of the window after step 1 lies outside `price`.
"""
function windowrates(price::AbstractVector{Float64}, window::UnitRange{Int64})::Vector{Float64}

    # the first step of the window with a price before it -
    start = max(first(window), 2)

    # the growth rate of each step from that first step to the last step of the window -
    rates = Float64[]
    for k in start:last(window)
        push!(rates, log(price[k] / price[k - 1]))
    end

    return rates
end

"""
    checkthreads() -> Nothing

Check that Julia runs on at most 10 threads, the limit of every pilot.

### Arguments
- None.

### Returns
- `Nothing`: the function returns when Julia runs on 10 threads or fewer.

### Example
```julia
checkthreads()
```

### Throws
- `ArgumentError`: when Julia runs on more than 10 threads; the message names the limit of 10 threads.
"""
function checkthreads()::Nothing

    # a pilot runs on at most 10 threads -
    if (Threads.nthreads() > 10)
        throw(ArgumentError("a pilot runs on at most 10 threads, but Julia runs on $(Threads.nthreads()) threads; " *
            "start Julia with -t 10 or fewer"))
    end

    return nothing
end

"""
    issmoke(args::Vector{String}) -> Bool

Return whether the command line of a pilot script asks for a smoke run. A smoke run runs the first few cases of the
pilot, with small markets and short phases, into a temporary folder, to check that the script works, and each pilot
script sets the number of cases of its smoke run. A pilot script takes no argument for the full pilot, or the one
argument `smoke` for a smoke run.

### Arguments
- `args::Vector{String}`: the arguments of the command line, `ARGS`.

### Returns
- `Bool`: the value `true` for `["smoke"]`, and `false` for no argument.

### Example
```julia
issmoke(["smoke"])   # true
issmoke(String[])    # false
```

### Throws
- `ArgumentError`: when the command line holds any other argument; the message shows the two allowed forms of the
  command.
"""
function issmoke(args::Vector{String})::Bool

    # the one argument smoke asks for a smoke run, and no argument asks for the full pilot -
    if (args == ["smoke"])
        return true
    elseif (isempty(args) == true)
        return false
    end

    # the script that runs, for the message -
    script = PROGRAM_FILE
    if (isempty(script) == true)
        script = "studies/pilots/<pilot script>.jl"
    end

    # any other argument is an error -
    throw(ArgumentError("the command line holds the arguments $(args), but a pilot script takes no argument or the " *
        "one argument smoke: julia -t 10 --project=studies --startup-file=no $(script) for the full pilot, or " *
        "julia -t 4 --project=studies --startup-file=no $(script) smoke for a smoke run"))
end

"""
    checksavedcase(loaded::NamedTuple, case::NamedTuple) -> Nothing

Check that a saved case matches the case of the pilot script, so that a summary never reads a run made with other
settings. The function compares the settings and the phases that `loadcase(...)` read from the file `settings.toml`
with the settings and the phases of the case, each converted with `tabledict(...)` as `savecase(...)` converts them.
The function also checks that the record of the saved case holds one row per step, from step 1 to the last step of
the last phase, because the summary of a pilot reads the value of step `k` from row `k` of the record.

### Arguments
- `loaded::NamedTuple`: the saved case, as `loadcase(...)` returns it.
- `case::NamedTuple`: the case, with the fields `name`, `settings`, and `phases`.

### Returns
- `Nothing`: the function returns when the saved case matches the case.

### Example
```julia
loaded = loadcase(joinpath(folder, case.name));
checksavedcase(loaded, case)
```

### Throws
- `ArgumentError`: when the saved settings differ from the settings of the case, when the saved phases differ from the
  phases of the case, or when the record does not hold one row per step from step 1 to the last step of the last
  phase; the message names the case.
"""
function checksavedcase(loaded::NamedTuple, case::NamedTuple)::Nothing

    # the saved settings must equal the settings of the case -
    if (loaded.settings != tabledict(case.settings))
        throw(ArgumentError("the saved settings of the case $(case.name) differ from the settings of the case; " *
            "remove the folder of the case and run the pilot again"))
    end

    # the saved phases must equal the phases of the case, one by one -
    if (length(loaded.phases) != length(case.phases))
        throw(ArgumentError("the case $(case.name) has $(length(case.phases)) phases, but its saved run has " *
            "$(length(loaded.phases)) phases; remove the folder of the case and run the pilot again"))
    end
    for k in eachindex(case.phases)
        if (loaded.phases[k] != tabledict(case.phases[k]))
            throw(ArgumentError("phase $(k) of the case $(case.name) differs from phase $(k) of its saved run; " *
                "remove the folder of the case and run the pilot again"))
        end
    end

    # row k of the record must be step k, from step 1 to the last step of the last phase -
    laststep = phaseends(case.phases)[end]
    if (loaded.record.step != collect(1:laststep))
        throw(ArgumentError("the record of the case $(case.name) does not hold one row per step from step 1 to step " *
            "$(laststep)"))
    end

    return nothing
end

"""
    numberlabel(x::Float64) -> String

Return the text of a number in a case name or a file name: a whole number without its decimal point, and any other
number as `string(x)` writes it.

### Arguments
- `x::Float64`: the number, for example the conformity J or the lean h.

### Returns
- `String`: the text of the number, for example `"2"` for `2.0` and `"-0.5"` for `-0.5`.

### Example
```julia
numberlabel(2.0)    # "2"
numberlabel(-0.5)   # "-0.5"
```

### Throws
- `InexactError`: when `x` is a whole number outside the range of `Int64`.
"""
function numberlabel(x::Float64)::String

    # a whole number loses its decimal point -
    if (isinteger(x) == true)
        return string(Int64(x))
    end

    return string(x)
end

"""
    graphwords(kind::String) -> String

Return the words that a plot title or a plot legend uses for a kind of social graph, from the name of the kind in the
settings of a case.

### Arguments
- `kind::String`: the name of the kind of social graph, `"grid"`, `"random"`, `"preferential"`, or `"smallworld"`.

### Returns
- `String`: the words of the kind of social graph, `"grid graph"`, `"random graph"`, `"preferential-attachment graph"`,
  or `"small-world graph"`; any other name comes back unchanged.

### Example
```julia
graphwords("preferential")   # "preferential-attachment graph"
graphwords("smallworld")     # "small-world graph"
```
"""
function graphwords(kind::String)::String

    # the words of each of the four kinds of social graph -
    if (kind == "grid")
        return "grid graph"
    elseif (kind == "random")
        return "random graph"
    elseif (kind == "preferential")
        return "preferential-attachment graph"
    elseif (kind == "smallworld")
        return "small-world graph"
    end

    # any other name keeps its name -
    return kind
end

"""
    factorkey(values::Tuple) -> Tuple

Return the key of one combination of factors, with fixed types: a string becomes a `String`, a whole number of an
integer type becomes an `Int64`, and any other real number becomes a `Float64`. A factor is a setting that a pilot
varies between its cases, such as the lean h, the graph, or the replicate. A summary table read back from a CSV file
can hold other types than the table that the pilot wrote, for example a short string type in place of `String`, so the
conversion makes the two tables give the same keys.

### Arguments
- `values::Tuple`: the values of the factors, in the order of the key columns.

### Returns
- `Tuple`: the values with the types `String`, `Int64`, and `Float64`; any other value comes back unchanged.

### Example
```julia
factorkey((SubString("base-x", 1, 4), Int32(2), 0.5))   # ("base", 2, 0.5)
```
"""
function factorkey(values::Tuple)::Tuple

    # convert each value to the type that the key uses -
    converted = Any[]
    for value in values
        if (value isa AbstractString)
            push!(converted, String(value))
        elseif (value isa Integer)
            push!(converted, Int64(value))
        elseif (value isa Real)
            push!(converted, Float64(value))
        else
            push!(converted, value)
        end
    end

    return Tuple(converted)
end

"""
    factorindex(summary::DataFrame, columns::Vector{Symbol}) -> Dict{Tuple, Int64}

Return the row of a summary table for each combination of factors. A factor is a setting that a pilot varies between
its cases, such as the lean h, the graph, or the replicate, and the summary table of a pilot holds one row per case.
The key of a row is the tuple of its values in the columns `columns`, in that order, converted by `factorkey(...)`, so
that a summary table read back from a CSV file gives the same keys.

### Arguments
- `summary::DataFrame`: the summary table, for example the table that a pilot writes or the same table read back from
  its CSV file.
- `columns::Vector{Symbol}`: the columns of the key, for example `[:budget, :h, :q, :kind, :r]`.

### Returns
- `Dict{Tuple, Int64}`: the row number of each key.

### Example
```julia
table = DataFrame(kind = ["grid", "grid"], r = [1, 2], level = [100.0, 90.0]);
index = factorindex(table, [:kind, :r]);
index[("grid", 2)]   # 2
```

### Throws
- `ArgumentError`: when the summary table lacks one of the columns `columns`, or when two rows of the summary table have
  the same key; the message names the column or the key.
"""
function factorindex(summary::DataFrame, columns::Vector{Symbol})::Dict{Tuple, Int64}

    # every column of the key must be in the table, even when the table has no row -
    for column in columns
        if ((String(column) in names(summary)) == false)
            throw(ArgumentError("the summary table has no column $(column)"))
        end
    end

    # the key of each row -
    index = Dict{Tuple, Int64}()
    for k in 1:nrow(summary)
        values = Any[]
        for column in columns
            push!(values, summary[k, column])
        end
        key = factorkey(Tuple(values))

        # two rows with the same factors would make each verdict ambiguous -
        if (haskey(index, key) == true)
            throw(ArgumentError("two rows of the summary table have the factors $(key)"))
        end
        index[key] = k
    end

    return index
end

"""
    factorvalue(summary::DataFrame, index::Dict, key::Tuple, column::Symbol) -> Union{Missing, Float64}

Return the value of one column of a summary table in the row of one combination of factors, or `missing` when the
summary table has no row with these factors. The function converts the key with `factorkey(...)` before the lookup, as
`factorindex(...)` converts the keys of the rows.

### Arguments
- `summary::DataFrame`: the summary table.
- `index::Dict`: the row of each combination of factors, from `factorindex(summary, columns)`.
- `key::Tuple`: the values of the factors, in the order of the columns of the index.
- `column::Symbol`: the name of the column, for example `:levelend`.

### Returns
- `Union{Missing, Float64}`: the value in the row with the factors `key`, as a `Float64`, or `missing` when no row has
  them or when the value is `missing`.

### Example
```julia
index = factorindex(table, [:kind, :r]);
factorvalue(table, index, ("grid", 2), :level)   # 90.0
factorvalue(table, index, ("grid", 3), :level)   # missing
```

### Throws
- `ArgumentError`: when the summary table has a row with the factors `key` but no column `column`.
"""
function factorvalue(summary::DataFrame, index::Dict, key::Tuple, column::Symbol)::Union{Missing, Float64}

    # an absent combination of factors has no value -
    converted = factorkey(key)
    if (haskey(index, converted) == false)
        return missing
    end

    return summary[index[converted], column]
end
