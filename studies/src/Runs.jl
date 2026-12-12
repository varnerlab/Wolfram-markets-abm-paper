# ------------------------------------------------------------------------------------------------ #
# Runs.jl
#
# The runner of the studies. A phase is a stretch of steps of one market in which every player who
# takes a seat enters with the same settings: the lean h, the conformity J, and the Hold preference μ
# of the entry mix, the distribution from which the player draws its policy; the chance q that the
# player is price-sensitive; and the starting cash and the starting shares of the player. A case is
# one named market run through a list of phases. The runner builds the market of
# a case, runs the phases in order, saves the run with its settings, its seeds, and the commit of the
# code, and runs many cases on several threads. A run made by this runner equals the same run made
# directly with `simulate(...)`. This file is included by `studies/Include.jl`.
#
# A phase is a NamedTuple with the field `steps`, the number of steps of the phase, and any of the
# fields `lean`, `conformity`, `hold`, `pricesensitive`, `cash`, and `holdings`. A phase keeps every
# setting that it does not name from the phase before it. The first phase takes them from the settings.
# A case is a NamedTuple `(name, settings, phases, snapshots)`. A case is done when the folder of the
# case holds the empty file `done`, which `savecase(...)` writes after every other file.
#
# Functions:
#
#   codecommit()                              the commit of the code, with `-dirty` for a tracked change
#   phaseends(phases)                         the last step of each phase
#   bincolumns(bins)                          the names of the columns of the bin shares
#   runcase(settings, phases)                 runs one market through a list of phases
#   savecase(folder, case, result, commit)    saves a case and its result into a folder
#   loadcase(folder)                          reads a saved case back
#   runcases(cases, folder)                   runs many cases on several threads and saves each case
#   tabledict(table)                          a NamedTuple as a Dict with string keys, for TOML
# ------------------------------------------------------------------------------------------------ #

"""
    codecommit() -> String

Return the commit of the code: the output of `git rev-parse HEAD` in the repository root, with `-dirty` added
when `git status --porcelain --untracked-files=no` lists a change to a tracked file.

### Arguments
- None.

### Returns
- `String`: the 40-character commit hash, followed by `-dirty` when a tracked file has a change.

### Example
```julia
commit = codecommit();
```

### Throws
- `ProcessFailedException`: when the repository root is not inside a git checkout, for example in a downloaded source
  archive, because the command `git rev-parse HEAD` then fails.
- `Base.IOError`: when the program `git` is not installed, because the command cannot start.
"""
function codecommit()::String

    # the repository root is two folders above this file -
    root = normpath(joinpath(@__DIR__, "..", ".."))

    # the commit of the code -
    commit = readchomp(Cmd(`git rev-parse HEAD`; dir = root))

    # the changes to tracked files -
    changes = readchomp(Cmd(`git status --porcelain --untracked-files=no`; dir = root))

    # mark the commit when a tracked file has a change -
    if (isempty(changes) == false)
        commit = commit * "-dirty"
    end
    return commit
end

"""
    phaseends(phases::Vector) -> Vector{Int64}

Return the last step of each phase: the running sums of the field `steps` of the phases.

### Arguments
- `phases::Vector`: the phases, each a NamedTuple with the field `steps`, or a Dict with the key `"steps"` (as `loadcase(...)` returns).

### Returns
- `Vector{Int64}`: the last step of each phase, for example `[10000, 20000]` for two phases of 10000 steps.

### Example
```julia
phaseends([(steps = 60,), (steps = 60,)])   # [60, 120]
```
"""
function phaseends(phases::Vector)::Vector{Int64}

    # add the steps of each phase to the steps of the phases before it -
    ends = Int64[]
    total = 0
    for phase in phases
        if (phase isa NamedTuple)
            total += phase.steps
        else
            total += phase["steps"]
        end
        push!(ends, total)
    end
    return ends
end

"""
    bincolumns(bins::Int64) -> Vector{Symbol}

Return the names of the columns of the table of bin shares, one for each bin from the lowest bin to the highest bin.
The bins run from `-B` to `B`, where the number of bins `bins` is `2B + 1`. The name of bin `-k` is `sell<k>`, the
name of bin `0` is `zero`, and the name of bin `k` is `buy<k>`.

### Arguments
- `bins::Int64`: the number of bins, an odd number from 3 to 39, the range that the market allows with the largest
  step `maxstep = 1`. With a largest step above `1`, the market allows fewer bins, and the market builder checks
  that limit.

### Returns
- `Vector{Symbol}`: the names `sell<B>` down to `sell1`, then `zero`, then `buy1` up to `buy<B>`.

### Example
```julia
bincolumns(5)   # [:sell2, :sell1, :zero, :buy1, :buy2]
```

### Throws
- `ArgumentError`: when `bins` is not an odd number from 3 to 39.
"""
function bincolumns(bins::Int64)::Vector{Symbol}

    # check the number of bins: an odd number from 3 to 39, the range that the market allows with maxstep = 1 -
    if (bins < 3 || bins > 39 || iseven(bins))
        throw(ArgumentError("bins must be an odd number from 3 to 39, but it is $(bins)"))
    end

    # the number of bins on each side of bin 0 -
    B = div(bins - 1, 2)

    # the names of the bins below bin 0, from the lowest bin up -
    columns = Symbol[]
    for k in B:-1:1
        push!(columns, Symbol("sell", k))
    end

    # the name of bin 0 -
    push!(columns, :zero)

    # the names of the bins above bin 0 -
    for k in 1:B
        push!(columns, Symbol("buy", k))
    end
    return columns
end

"""
    tabledict(table::NamedTuple) -> Dict{String, Any}

Return a NamedTuple as a Dict with string keys, with each tuple turned into a Vector, because a TOML file has
string keys and no tuples.

### Arguments
- `table::NamedTuple`: the settings or one phase.

### Returns
- `Dict{String, Any}`: one entry for each field of `table`, under the name of the field as a `String`, with each tuple
  turned into a `Vector` and every other value unchanged.

### Example
```julia
tabledict((side = 16, windows = (10.0, 40.0)))   # Dict("side" => 16, "windows" => [10.0, 40.0])
```
"""
function tabledict(table::NamedTuple)::Dict{String, Any}

    # copy each field, and turn each tuple into a Vector -
    result = Dict{String, Any}()
    for name in keys(table)
        value = table[name]
        if (value isa Tuple)
            value = collect(value)
        end
        result[String(name)] = value
    end
    return result
end

"""
    runcase(settings::NamedTuple, phases::Vector; snapshots::Vector{Int64} = Int64[], binevery::Int64 = 500) -> NamedTuple

Run one market through a list of phases. The function builds the market from the settings merged with the first
phase. Before each later phase, the function sets the entry mix and the starting budget of new players from the
settings merged with every phase up to and including that phase. Inside a phase, the function runs the market in
pieces that end at every step that is a multiple of `binevery` and at the last step of the phase. After each piece,
the function reads the bin shares: the shares of the social players in each of the bins from `-B` to `B`, where the
number of bins `settings.bins` is `2B + 1`. The bin of a social player is the sum of the values that the traders
whom the social player follows show, scaled to the range from `-B` to `B` and rounded to a whole number: their
intentions (Buy 1, Hold 0, Sell -1) when `settings.reading` is `"intention"`, and their colors when
`settings.reading` is `"color"`. The record equals the record of one call of `simulate(...)` when the phases change
no setting.

### Arguments
- `settings::NamedTuple`: the settings, with every field of `baselinesettings()`.
- `phases::Vector`: the phases, each a NamedTuple with the field `steps`, and any of the fields `lean`, `conformity`, `hold`, `pricesensitive`, `cash`, and `holdings`.
  In a case with more than one phase, the value of the field `cash` is a `Float64`, for example `2000.0`, and the value
  of the field `holdings` is an `Int64`, for example `20`, in the settings and in every phase, because before each later
  phase the function passes both values of the settings merged with every phase up to that phase to
  `setstartingbudget!(...)`.
- `snapshots::Vector{Int64}`: the absolute steps at which to take a snapshot of every player.
- `binevery::Int64`: the number of steps between two rows of the table `bins`.

### Returns
- `NamedTuple`: the fields `record`, the joined record of every step; `colorcounts`, the joined color counts;
  `snapshots`, every snapshot; `leavers`, the empty table of leavers of the last piece; and `bins`, the table with one row
  per piece and the columns `step`, then `bincolumns(settings.bins)`, then `nonzero` (1 minus `zero`).

### Example
```julia
result = runcase(merge(baselinesettings(), (side = 16,)), [(steps = 120,)]; binevery = 50);
result.bins.step   # [50, 100, 120]
```

### Throws
- `ArgumentError`: when `phases` is empty, when `binevery` is less than 1, when a phase has no field `steps`, or when a phase
  has a field other than `steps`, `lean`, `conformity`, `hold`, `pricesensitive`, `cash`, and `holdings`.
- `MethodError`: when the case has a later phase and, in the settings merged with every phase up to that later phase,
  the field `cash` holds a value that is not a `Float64` or the field `holdings` a value that is not an `Int64`, as
  `setstartingbudget!(...)` throws. The settings or an earlier phase can set the wrong type, even when the later phase
  names neither field.
"""
function runcase(settings::NamedTuple, phases::Vector; snapshots::Vector{Int64} = Int64[], binevery::Int64 = 500)::NamedTuple

    # check the arguments -
    if (isempty(phases))
        throw(ArgumentError("a case needs at least one phase"))
    end
    if (binevery < 1)
        throw(ArgumentError("binevery must be at least 1, but it is $(binevery)"))
    end

    # check the field names of every phase, because a field outside the allowed names would be saved but have no effect -
    allowed = (:steps, :lean, :conformity, :hold, :pricesensitive, :cash, :holdings)
    for phase in phases
        if (haskey(phase, :steps) == false)
            throw(ArgumentError("a phase needs the field steps"))
        end
        for name in keys(phase)
            if ((name in allowed) == false)
                throw(ArgumentError("a phase has the field $(name), but the allowed fields are steps, lean, conformity, hold, pricesensitive, cash, and holdings; put any other setting in the settings"))
            end
        end
    end

    # build the market from the settings merged with the first phase -
    current = merge(settings, phases[1])
    market = buildmarket(current)

    # the pieces of the run, and the table of bin shares -
    records = DataFrame[]
    counts = Matrix{Int64}[]
    taken = NamedTuple[]
    leavers = DataFrame()
    columns = bincolumns(Int64(settings.bins))
    bins = DataFrame(step = Int64[])
    for name in columns
        bins[!, name] = Float64[]
    end
    bins[!, :nonzero] = Float64[]

    # run the phases in order -
    phaseend = 0
    for k in eachindex(phases)

        # a later phase sets the entry mix and the starting budget of new players -
        if (k > 1)
            current = merge(current, phases[k])
            setentrymix!(market, buildentrymix(current))
            setstartingbudget!(market, current.cash, current.holdings)
        end
        phaseend += phases[k].steps

        # run the phase in pieces that end at a multiple of binevery or at the end of the phase -
        while (market.steps < phaseend)
            nextbin = (div(market.steps, binevery) + 1) * binevery
            stop = min(phaseend, nextbin)
            piece = simulate(market, stop - market.steps; snapshots = snapshots, leavers = false)
            push!(records, piece.record)
            push!(counts, piece.colorcounts)
            append!(taken, piece.snapshots)
            leavers = piece.leavers

            # read the bin shares after the piece -
            shares = binshares(market)
            row = Any[Int64(market.steps)]
            for share in shares
                push!(row, share)
            end
            push!(row, 1.0 - shares[div(length(shares) + 1, 2)])
            push!(bins, row)
        end
    end

    # join the pieces -
    return (record = reduce(vcat, records), colorcounts = reduce(vcat, counts), snapshots = taken, leavers = leavers, bins = bins)
end

"""
    savecase(folder::String, case::NamedTuple, result::NamedTuple, commit::String) -> String

Save a case and its result into the folder `folder`: first the function removes the file `done` of an earlier save, then the function writes the files of `saverun(...)`, the file `bins.csv`, the file
`settings.toml`, and last the empty file `done`, which marks the case as finished. The file `settings.toml` holds
the table `settings` (the settings of the case, with each tuple as an array), the array of tables `phases`, and the
table `provenance` with the fields `name`, `commit`, and `julia`, the version of Julia.

### Arguments
- `folder::String`: the folder of the case.
- `case::NamedTuple`: the case, with the fields `name`, `settings`, `phases`, and `snapshots`.
- `result::NamedTuple`: the result of `runcase(...)` for the case.
- `commit::String`: the commit of the code, from `codecommit()`.

### Returns
- `String`: the folder `folder`.

### Example
```julia
savecase("runs/two", case, result, codecommit())
```
"""
function savecase(folder::String, case::NamedTuple, result::NamedTuple, commit::String)::String

    # remove the file done of an earlier save, so that a failed save does not leave a finished mark -
    mkpath(folder)
    rm(joinpath(folder, "done"); force = true)

    # the files of the run -
    saverun(folder, result)

    # the table of bin shares -
    CSV.write(joinpath(folder, "bins.csv"), result.bins)

    # the settings, the phases, and the provenance of the case -
    phasetables = Dict{String, Any}[]
    for phase in case.phases
        push!(phasetables, tabledict(phase))
    end
    provenance = Dict{String, Any}("name" => case.name, "commit" => commit, "julia" => string(VERSION))
    document = Dict{String, Any}("settings" => tabledict(case.settings), "phases" => phasetables, "provenance" => provenance)
    f = open(joinpath(folder, "settings.toml"), "w")
    TOML.print(f, document)
    close(f)

    # the empty file that marks the case as finished, written last -
    close(open(joinpath(folder, "done"), "w"))
    return folder
end

"""
    loadcase(folder::String) -> NamedTuple

Read a case that `savecase(...)` saved into the folder `folder`.

### Arguments
- `folder::String`: the folder of the case.

### Returns
- `NamedTuple`: the fields `settings`, the Dict of the table `settings`, to which the function adds each of the
  entries `bins`, `maxstep`, `reading`, `fill`, `tolerance`, and `fillchance` that the file lacks, with its value in
  `baselinesettings()`; `phases`, the Vector of Dicts of the array of tables `phases`; `record`, the record of the
  run; and `bins`, the table of bin shares.

### Example
```julia
loaded = loadcase("runs/two");
phaseends(loaded.phases)   # [60, 120]
```

### Throws
- `ArgumentError`: when the folder holds no file `done`, because a save of the case did not finish.
"""
function loadcase(folder::String)::NamedTuple

    # a folder without the file done holds a save that did not finish -
    if (isfile(joinpath(folder, "done")) == false)
        throw(ArgumentError("the folder $(folder) holds no file done, so its save did not finish"))
    end

    # the settings and the phases -
    document = TOML.parsefile(joinpath(folder, "settings.toml"))

    # a case saved before the settings bins, maxstep, reading, fill, tolerance, and fillchance existed lacks them; add each
    # missing entry with its baseline value -
    baseline = tabledict(baselinesettings())
    for key in ["bins", "maxstep", "reading", "fill", "tolerance", "fillchance"]
        if (haskey(document["settings"], key) == false)
            document["settings"][key] = baseline[key]
        end
    end

    # the table of bin shares, with the types that the runner wrote, for the saved number of bins -
    types = Dict{Symbol, DataType}(:step => Int64)
    for name in bincolumns(Int64(document["settings"]["bins"]))
        types[name] = Float64
    end
    types[:nonzero] = Float64
    bins = CSV.read(joinpath(folder, "bins.csv"), DataFrame; types = types)

    # the record of the run -
    record = loadrun(folder).record
    return (settings = document["settings"], phases = document["phases"], record = record, bins = bins)
end

"""
    runcases(cases::Vector, folder::String; binevery::Int64 = 500) -> Int64

Run each case that is not done, on several threads, and save each case with `savecase(...)` into the folder
`joinpath(folder, case.name)`. A case is done when its folder holds the file `done`. A case whose folder exists
without a file `done` runs again and replaces the files of its folder. The function prints one line for each
finished case, with the name of the case and the number of cases finished so far out of the number of cases to run,
for example `finished r3 (2 of 6)`. Each case builds its own market and writes only its own folder, so the same
settings give the same run on one thread or on many.

### Arguments
- `cases::Vector`: the cases, each a NamedTuple with the fields `name`, `settings`, `phases`, and `snapshots`.
- `folder::String`: the folder that holds one folder for each case.
- `binevery::Int64`: the number of steps between two rows of the table `bins` of each case.

### Returns
- `Int64`: the number of cases that the function ran.

### Example
```julia
runcases(cases, "output/pilot"; binevery = 500)
```

### Throws
- `ArgumentError`: when two cases have the same name.
"""
function runcases(cases::Vector, folder::String; binevery::Int64 = 500)::Int64

    # check that the names of the cases differ, because each name is a folder -
    names = Set{String}()
    for case in cases
        if (case.name in names)
            throw(ArgumentError("two cases have the name \"$(case.name)\""))
        end
        push!(names, case.name)
    end

    # collect the cases that are not done -
    todo = []
    for case in cases
        if (isfile(joinpath(folder, case.name, "done")) == false)
            push!(todo, case)
        end
    end

    # the commit of the code, read once before the threads start -
    commit = codecommit()

    # run the cases, each thread with its own market, and print under a lock -
    printlock = ReentrantLock()
    finished = 0
    total = length(todo)
    Threads.@threads for k in eachindex(todo)
        case = todo[k]
        result = runcase(case.settings, case.phases; snapshots = case.snapshots, binevery = binevery)
        savecase(joinpath(folder, case.name), case, result, commit)

        # print one line and count, while holding the lock -
        lock(printlock)
        try
            finished += 1
            println("finished ", case.name, " (", finished, " of ", total, ")")
        finally
            unlock(printlock)
        end
    end
    return total
end
