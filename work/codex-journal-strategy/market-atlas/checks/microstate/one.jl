# Replay any of the 400 selected starts using the complete warm-up and all six sessions.
include("replay.jl")

# Use the seed to retrieve all generator settings, including the two equal exchange populations.
function replay_one(seed)
    table = CSV.read(joinpath(ARCHIVE_DIR,"markets.csv"),DataFrame;ntasks=1,stringtype=String)
    rows = filter(:seed=> ==(seed),table)
    nrow(rows)==1 || error("Choose one seed from Markets-400/markets.csv.")
    row = NamedTuple(first(eachrow(rows)))
    side = isqrt(row.population÷2) # each exchange has side squared investors
    @assert 2side^2==row.population && row.accepted
    reproduce(merge(row,(;side,delay=1,fixed=true)))
    println("Verified all six sessions and all seven checks for start ",seed,".")
end

# Validate the command-line seed.
replay_one(parse(Int,only(ARGS)))
