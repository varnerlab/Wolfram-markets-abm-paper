# Embed the original Julia figures for the reviewed histories in a standalone offline reader.
using CSV, DataFrames # read the qualified catalog and benchmark rates
using Printf, Base64 # format values and embed each original plot
const DEST = "Baseline-Markets"
const SOURCE_LIBRARY = "checks/baseline"
const DISPLAY_GRAPH = Dict("grid"=>"Grid","smallworld"=>"Small-world",
    "random"=>"Random","preferential"=>"Preferential attachment")

# Keep identifiers exact and use thousands separators only for displayed counts.
human_count(n) = replace(string(n),r"(?<=\d)(?=(?:\d{3})+$)"=>",")

# Store both views without relying on a local server or a network connection.
function visual_item(row)
    @assert row.accepted && row.mask=="1111111"
    @assert row.path=="paths/market-$(row.seed).csv.gz" && isfile(joinpath(DEST,row.path))
    src(kind) = "data:image/svg+xml;base64,"*base64encode(read(joinpath(SOURCE_LIBRARY,"panels","$kind-$(row.seed).svg")))
    graph = DISPLAY_GRAPH[row.graph]
    title = "$(human_count(row.population)) · $graph · $(row.seed)"
    scale = @sprintf("%.3f",row.sd)
    return """{n:"$(row.population)",seed:"$(row.seed)",graph:"$graph",label:"$title",sd:"$scale",file:"$(row.path)",chart:"$(src("market"))",detail:"$(src("sessions"))"}"""
end

# Report the rate at each size without discarding failures or charging cached paths as new samples.
function rate_line(r)
    percent = @sprintf("%.1f%%",100r.rate)
    per_hour = ismissing(r.per_hour) ? "Unavailable" : @sprintf("%.1f",r.per_hour)
    return "<tr><td>$(human_count(r.population))</td><td>$(human_count(r.listeners))</td><td>$(r.attempts)</td><td>$(r.passes)</td><td>$percent</td><td>$per_hour</td></tr>"
end

# Bind each displayed figure to its reviewed price digest and each count to the full set of attempts.
function publish_reader()
    index = CSV.read(joinpath(DEST,"markets.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
    reviewed = CSV.read(joinpath(SOURCE_LIBRARY,"reviewed.csv"),DataFrame;ntasks=1)
    rates = CSV.read(joinpath(DEST,"rates.csv"),DataFrame;ntasks=1)
    speeds = CSV.read(joinpath(DEST,"worker-rates.csv"),DataFrame;ntasks=1)
    eight = filter(:workers=> ==(8),speeds)
    observed = leftjoin(select(rates,Not(:per_hour)),select(eight,:population,:passes_per_hour=>:per_hour);on=:population,order=:left)
    attempts = CSV.read(joinpath(DEST,"attempts.csv"),DataFrame;ntasks=1)
    @assert allunique(index.seed) && allunique(index.price_digest) && allunique(reviewed.seed)
    @assert Set(index.seed)==Set(reviewed.seed)==Set(attempts.seed[attempts.accepted])
    @assert count(attempts.accepted)==nrow(index)==sum(rates.passes)
    @assert nrow(attempts)==sum(rates.attempts)
    @assert sort(select(index,[:seed,:price_digest]),:seed)==sort(select(reviewed,[:seed,:price_digest]),:seed)
    table = innerjoin(index,reviewed;on=[:seed,:price_digest],order=:left)
    visible = filter(:visible=>identity,table)
    @assert nrow(visible)>0
    ns = sort(unique(visible.population);rev=true)
    graphs = sort(unique([DISPLAY_GRAPH[g] for g in visible.graph]))
    sizes = join(["<option value=\"$n\">$(human_count(n))</option>" for n in ns])
    labels = join(["<option>$g</option>" for g in graphs])
    data = join([visual_item(r) for r in eachrow(visible)],",\n")
    page = read("checks/baseline/library-page.html",String)
    html = replace(page,"@@COUNT@@"=>string(nrow(index)),"@@TOTAL@@"=>human_count(nrow(attempts)),
        "@@SIZES@@"=>sizes,"@@GRAPHS@@"=>labels,"@@RATES@@"=>join(rate_line.(eachrow(observed))),
        "@@DATA@@"=>data)
    @assert !occursin("@@",html) && count("data:image/svg+xml;base64,",html)==2nrow(visible)
    save = joinpath(DEST,"Library.html")
    write(save,html)
    CSV.write(joinpath(DEST,"reviewed.csv"),reviewed)
    println("Embedded ",nrow(visible)," visually reviewed histories with two views each from ",nrow(index)," numerical passes.")
end

# Updated plots remain private until their overview and expanded sessions have been inspected.
if abspath(PROGRAM_FILE)==@__FILE__
    publish_reader()
end
