# Assemble all six-session histories, including failures, with one file per distinct experimental run.
include("library-export.jl")
const ALL_DIR = "All-Markets"

# A pilot baseline must exactly match the corresponding row in the full study.
function experimental_runs()
    @assert isfile(joinpath(LIBRARY,"verified.txt"))
    base,log = recorded_batches()
    @assert nrow(base)==2048 && nrow(log)==128
    pilot = CSV.read(joinpath(LIBRARY,"pilot","histories.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
    common = sort(filter(:arm=> ==("base"),pilot),:seed)
    independent = sort(filter(r->r.population==131072 && r.case_index<=64,base),:seed)
    cols = [PUBLIC_COLUMNS;:output]
    @assert nrow(common)==64 && isequal(independent[:,cols],common[:,cols])
    base.arm = fill("base",nrow(base))
    changed = filter(:arm=> !=("base"),pilot)
    all = vcat(base,changed;cols=:setequal)
    @assert nrow(all)==2240 && allunique(all,[:seed,:arm]) && allunique(all.output)
    @assert Set(all.seed)==Set(base.seed) && count(all.accepted)==count(base.accepted)+count(changed.accepted)
    return sort(all,[:population,:case_index,:arm])
end

# Retain the same session labels and rate units as in the qualifying library.
function export_experiment(r)
    name = "paths/$(r.seed)-$(r.arm).csv.gz"
    dest = joinpath(ALL_DIR,name)
    t = CSV.read(r.output,DataFrame;ntasks=1)
    @assert size(t)==(2340,26) && t.minute==1:2340
    table = bars(t)
    save_table(dest,table)
    back = CSV.read(dest,DataFrame;ntasks=1)
    @assert isequal(back,table)
    rates = diff(log.(reshape(back.price,390,6));dims=1)
    @assert isapprox(vec(rates),collect(skipmissing(back.g_per_minute));atol=1e-10)
    @assert r.accepted==(r.mask=="1111111") && r.failures==count(==('0'),r.mask)
    return (;path=name,price_digest=bytes2hex(sha256(reinterpret(UInt8,back.price))))
end

# Check the membership of the two catalogs against the entire baseline and pilot ledger.
function full_catalog()
    rows = experimental_runs()
    mkpath(joinpath(ALL_DIR,"paths"))
    extra = Vector{NamedTuple}(undef,nrow(rows))

    # Give each worker a complete record and a unique output file.
    Threads.@threads :greedy for i in 1:nrow(rows)
        extra[i] = export_experiment(rows[i,:])
    end
    ledger = hcat(select(rows,[PUBLIC_COLUMNS;:arm]),DataFrame(extra))
    @assert allunique(ledger.price_digest) && allunique(ledger.path)
    @assert Set(basename.(ledger.path))==Set(readdir(joinpath(ALL_DIR,"paths")))
    new = CSV.read(joinpath(COLLECTION,"markets.csv"),DataFrame;ntasks=1)
    old = CSV.read(joinpath(LIBRARY,"source","markets.csv"),DataFrame;ntasks=1)
    @assert Set(new.price_digest)==Set(ledger.price_digest[ledger.accepted .& (ledger.arm.=="base")])
    @assert isempty(intersect(old.price_digest,ledger.price_digest))
    save_table(joinpath(ALL_DIR,"histories.csv"),ledger)

    # Provide one sampling index with explicit study names and paths relative to the atlas directory.
    for (index,folder) in ((old,"Market-Library"),(new,COLLECTION))
        index.collection = fill(folder,nrow(index))
        index.path = joinpath.(folder,index.path)
    end
    combined = vcat(old,new)
    @assert allunique(combined.seed) && allunique(combined.price_digest) && all(isfile,combined.path)
    save_table("qualifying-markets.csv",combined)
    println("Verified ",nrow(ledger)," histories, ",2334nrow(ledger)," within-session rates and ",nrow(combined)," distinct passes across both collections.")
end

# Publish the index only after reading and validating each file.
if abspath(PROGRAM_FILE)==@__FILE__
    full_catalog()
end
