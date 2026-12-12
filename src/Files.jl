# ------------------------------------------------------------------------------------------------ #
# Files.jl: saving and loading runs and graphs
# ------------------------------------------------------------------------------------------------ #
# A run goes into one folder with three files: record.csv, leavers.csv, and snapshots.jld2. A graph
# goes into one .jld2 file. The .jld2 files hold plain arrays, numbers, and strings under plain
# string keys, so that a file stays readable if the types of the package change.
#
#   saverun(folder, run)         writes a run into a folder
#   loadrun(folder)              reads a run back, with the same fields and types as simulate(...)
#   savegraph(path, graph)       writes a social graph into one .jld2 file
#   loadgraph(path)              reads a social graph back
# ------------------------------------------------------------------------------------------------ #

"""
    saverun(folder::String, run::NamedTuple) -> String

Write a run, the NamedTuple that `simulate(...)` returns, into the folder `folder`. The function creates the
folder if it does not exist, and replaces the files of the same names if they exist. It writes three files:
`record.csv` (the record), `leavers.csv` (the players who left), and `snapshots.jld2` (the color counts and
the snapshots, as plain arrays). The CSV files hold each `Float64` as the shortest text that reads back to
the same number, so `loadrun(...)` returns the values without any rounding. The field `rules` of each
snapshot in `snapshots.jld2` holds rule numbers, and a rule number means a base rule only together with the
number of bins `bins` and the largest step `maxstep` of the market, which the file does not hold, so the
reader of a saved run needs the settings `bins` and `maxstep` of the market that made the run.

### Arguments
- `folder::String`: the folder to write into.
- `run::NamedTuple`: the run, with the fields `record`, `colorcounts`, `snapshots`, and `leavers`.

### Returns
- `String`: the folder `folder`.

### Example
```julia
run = simulate(market, 400; snapshots = [200, 400]);
saverun("runs/baseline-1", run)   # writes record.csv, leavers.csv, and snapshots.jld2
```
"""
function saverun(folder::String, run::NamedTuple)::String

    # create the folder, and write the two tables -
    mkpath(folder)
    CSV.write(joinpath(folder, "record.csv"), run.record)
    CSV.write(joinpath(folder, "leavers.csv"), run.leavers)

    # open the .jld2 file, and store the color counts and the number of snapshots -
    f = jldopen(joinpath(folder, "snapshots.jld2"), "w")
    number_of_snapshots = length(run.snapshots)
    f["colorcounts"] = run.colorcounts
    f["number_of_snapshots"] = number_of_snapshots

    # store the fields of each snapshot under keys built from the index of the snapshot -
    for k in 1:number_of_snapshots
        snapshot = run.snapshots[k]
        f["snapshot$(k)/step"] = snapshot.step
        f["snapshot$(k)/colors"] = snapshot.colors
        f["snapshot$(k)/cash"] = snapshot.cash
        f["snapshot$(k)/holdings"] = snapshot.holdings
        f["snapshot$(k)/age"] = snapshot.age
        f["snapshot$(k)/rules"] = snapshot.rules
        f["snapshot$(k)/pricesensitive"] = snapshot.pricesensitive
    end
    close(f)

    # return the folder -
    return folder
end

"""
    loadrun(folder::String) -> NamedTuple

Read a run that `saverun(...)` wrote into the folder `folder`. The function returns a NamedTuple with the
same four fields, in the same order, and with the same element types as `simulate(...)` returns: `record`,
`colorcounts`, `snapshots`, and `leavers`. The reader gets the column types of `record` and `leavers` from
the package, so a run with no leaver loads with the ten typed columns and zero rows.

### Arguments
- `folder::String`: the folder that holds `record.csv`, `leavers.csv`, and `snapshots.jld2`.

### Returns
- `NamedTuple`: the run, equal to the run that `saverun(...)` wrote.

### Throws
- `ArgumentError`: the folder, or one of the three files, does not exist.

### Example
```julia
run = loadrun("runs/baseline-1");
run.record.price   # the dealer's price after each step
```
"""
function loadrun(folder::String)::NamedTuple

    # check that the folder and the three files exist -
    if (isdir(folder) == false)
        throw(ArgumentError("the folder $(folder) does not exist"))
    end
    recordpath = joinpath(folder, "record.csv")
    leaverspath = joinpath(folder, "leavers.csv")
    snapshotspath = joinpath(folder, "snapshots.jld2")
    for path in [recordpath, leaverspath, snapshotspath]
        if (isfile(path) == false)
            throw(ArgumentError("the file $(path) does not exist"))
        end
    end

    # the column types of the two tables, so that an empty file still has typed columns -
    recordtypes = Dict{String,DataType}()
    for name in ["step", "buys", "sells", "matched", "dealer", "filled", "canceled", "rejected", "buyqueue", "sellqueue", "left", "pricesensitive", "panicsocial"]
        recordtypes[name] = Int64
    end
    for name in ["price", "buyshare", "sellshare", "canbuy", "cansell", "meansignal", "meanslope", "meanholdshare"]
        recordtypes[name] = Float64
    end
    leavertypes = Dict{String,DataType}()
    for name in ["step", "seat", "age", "holdings"]
        leavertypes[name] = Int64
    end
    for name in ["meansignal", "slope", "holdshare", "rest", "cash"]
        leavertypes[name] = Float64
    end
    leavertypes["pricesensitive"] = Bool

    # read the two tables -
    record = CSV.read(recordpath, DataFrame; types = recordtypes)
    leavers = CSV.read(leaverspath, DataFrame; types = leavertypes)
    select!(leavers, ["step", "seat", "age", "pricesensitive", "meansignal", "slope", "holdshare", "rest", "cash", "holdings"])

    # read the color counts and the snapshots from the .jld2 file -
    data = JLD2.load(snapshotspath)
    number_of_snapshots = data["number_of_snapshots"]
    snapshots = NamedTuple[]
    for k in 1:number_of_snapshots
        snapshot = (step = data["snapshot$(k)/step"], colors = data["snapshot$(k)/colors"], cash = data["snapshot$(k)/cash"],
            holdings = data["snapshot$(k)/holdings"], age = data["snapshot$(k)/age"], rules = data["snapshot$(k)/rules"],
            pricesensitive = data["snapshot$(k)/pricesensitive"])
        push!(snapshots, snapshot)
    end

    # return the run, with the fields in the order of simulate(...) -
    return (record = record, colorcounts = data["colorcounts"], snapshots = snapshots, leavers = leavers)
end

"""
    savegraph(path::String, graph::MySocialGraphModel) -> String

Write a social graph into the `.jld2` file `path`, replacing the file if it exists. The file holds the kind
of the graph as its name (a string, e.g., `"PreferentialSocialGraph"`), the lists of followed traders, and
the attention weights. The function creates the folder of the file if it does not exist.

### Arguments
- `path::String`: the file to write, e.g., `"graphs/preferential-1.jld2"`.
- `graph::MySocialGraphModel`: the social graph.

### Returns
- `String`: the path `path`.

### Example
```julia
savegraph("graphs/preferential-1.jld2", graph)   # graph comes from build(MySocialGraphModel, ...)
```
"""
function savegraph(path::String, graph::MySocialGraphModel)::String

    # create the folder of the file -
    folder = dirname(path)
    if (isempty(folder) == false)
        mkpath(folder)
    end

    # the name of the kind: the name of its type -
    kindname = string(nameof(typeof(graph.kind)))

    # write the name, the followed lists, and the attention weights -
    f = jldopen(path, "w")
    f["kind"] = kindname
    f["followed"] = graph.followed
    f["attention"] = graph.attention
    close(f)

    # return the path -
    return path
end

"""
    loadgraph(path::String) -> MySocialGraphModel

Read a social graph that `savegraph(...)` wrote into the file `path`. The function turns the stored name of
the kind back into its tag type, e.g., `"GridSocialGraph"` into `GridSocialGraph()`.

### Arguments
- `path::String`: the `.jld2` file.

### Returns
- `MySocialGraphModel`: the social graph, equal to the graph that `savegraph(...)` wrote.

### Throws
- `ArgumentError`: the file does not exist, or it names a kind of graph that the package does not have.

### Example
```julia
graph = loadgraph("graphs/preferential-1.jld2");
graph.kind   # PreferentialSocialGraph()
```
"""
function loadgraph(path::String)::MySocialGraphModel

    # check that the file exists -
    if (isfile(path) == false)
        throw(ArgumentError("the file $(path) does not exist"))
    end

    # read the stored values -
    data = JLD2.load(path)
    kindname = data["kind"]

    # turn the name of the kind back into its tag type -
    if (kindname == "GridSocialGraph")
        kind = GridSocialGraph()
    elseif (kindname == "RandomSocialGraph")
        kind = RandomSocialGraph()
    elseif (kindname == "PreferentialSocialGraph")
        kind = PreferentialSocialGraph()
    elseif (kindname == "SmallWorldSocialGraph")
        kind = SmallWorldSocialGraph()
    else
        throw(ArgumentError("the kind of graph $(kindname) is not one of the kinds of the package"))
    end

    # build the graph from the kind and the two nested vectors -
    graph = MySocialGraphModel() # an empty graph
    graph.kind = kind
    graph.followed = data["followed"]
    graph.attention = data["attention"]
    return graph
end
