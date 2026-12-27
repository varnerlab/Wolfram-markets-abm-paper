# Embed the original Julia figures for the reviewed histories in a standalone offline reader.
using CSV, DataFrames # read the qualified catalog and benchmark rates
using Printf, Base64, Statistics # format values and embed each original plot
const DEST = "Markets-400"
const SOURCE_LIBRARY = "checks/balanced"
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
    title = "$(human_count(row.population)) · #$(row.number) · $graph · $(row.seed)"
    source = Dict("Baseline-Markets"=>"Balanced baseline","Market-Library"=>"Earlier exploration","Supplement"=>"Targeted supplement")[row.collection]
    listener = human_count(row.limit)
    count = human_count(row.unique_count)
    entropy = @sprintf("%.4f",row.theory_H)
    energy = replace(@sprintf("%.4f",abs(row.mean_E)==0 ? 0.0 : row.mean_E),"-"=>"−")
    pref = row.social==0 ? "0 · Neutral" : "−0.75 · Contrarian"
    scale = @sprintf("%.3f",row.sd)
    return """{n:"$(row.population)",seed:"$(row.seed)",graph:"$graph",label:"$title",number:"$(row.number)",listen:"$listener",pref:"$pref",entropy:"$entropy",energy:"$energy",distinct:"$count",source:"$source",sd:"$scale",file:"$(row.path)",chart:"$(src("market"))",detail:"$(src("sessions"))"}"""
end

# Compare the selected counts to the fixed-attempt baseline at each population.
function rate_line(r,index)
    t = filter(:population=>==(r.population),index)
    a,b,c = [count(==(name),t.collection) for name in ("Baseline-Markets","Market-Library","Supplement")]
    @assert a+b+c==100 && a==r.passes && r.attempts==512
    percent = @sprintf("%.1f%%",100r.rate)
    return "<tr><td>$(human_count(r.population))</td><td>$(human_count(r.listeners))</td><td>$a</td><td>$b</td><td>$c</td><td>100</td><td>$a / 512 · $percent</td></tr>"
end

# Summarize the same five scalar checks by population, keeping all sessions of a start together.
function medians_table(t,bounds)
    fields = Symbol.(bounds.metric)
    @assert fields==[:excess_kurtosis,:signed1,:abs1,:abs10,:abs50]
    subsets = groupby(t,:population)
    summaries = [merge((;population=first(g.population),markets=nrow(g)),
        NamedTuple{Tuple(fields)}(Tuple(median(g[!,key]) for key in fields))) for g in subsets]
    data = DataFrame(summaries)
    @assert nrow(data)==4 && all(data.markets.==100)
    CSV.write(joinpath(DEST,"medians.csv"),data)
    lines = String[]

    # Show the SPY reference last and format only the displayed values.
    for i in 1:5
        label = i==5 ? "SPY" : human_count(data.population[i])
        values = i==5 ? bounds.median : collect(data[i,fields])
        entries = [replace(@sprintf("%.4f",v),"-"=>"−") for v in values]
        push!(lines,"<tr><td>$label</td><td>"*join(entries,"</td><td>")*"</td></tr>")
    end
    return join(lines)
end

# Require exact review, selection and price identities before displaying a history.
function build_reader()
    readset(name) = CSV.read(joinpath(DEST,name*".csv"),DataFrame;ntasks=1,stringtype=String)
    t = CSV.read(joinpath(DEST,"markets.csv"),DataFrame;ntasks=1,stringtype=String,types=Dict(:mask=>String))
    reviews = readset("reviewed")
    rates = sort(readset("baseline-rates"),:population;rev=true)
    selected = filter(:selected=>identity,readset("attempts"))
    @assert allunique(t.seed) && allunique(t.price_digest) && nrow(t)==400
    @assert all(t.accepted) && all(reviews.visible) && all(selected.accepted)
    @assert isequal(t[:,[:seed,:price_digest]],reviews[:,[:seed,:price_digest]])
    @assert Set(t.seed)==Set(selected.seed) && nrow(selected)==400
    @assert all(nrow(g)==25 for g in groupby(t,[:population,:graph]))
    graphs = sort([DISPLAY_GRAPH[g] for g in unique(t.graph)])
    sizes = join(["<option value=\"$n\">$(human_count(n))</option>" for n in rates.population])
    labels = join(["<option>$g</option>" for g in graphs])
    source = read(joinpath(SOURCE_LIBRARY,"library-page.html"),String)
    html = replace(source,"@@SIZES@@"=>sizes,"@@GRAPHS@@"=>labels,
        "@@RATES@@"=>join([rate_line(r,t) for r in eachrow(rates)]),
        "@@SUMMARY@@"=>medians_table(t,readset("spy-bounds")),
        "@@MEDIAN@@"=>@sprintf("%.3f",median(t.sd)),
        "@@DATA@@"=>join(visual_item.(eachrow(t)),",\n"))
    @assert !occursin("@@",html) && count("data:image/svg+xml;base64,",html)==800
    write(joinpath(DEST,"Library.html"),html)
    println("Embedded 800 reviewed plots with the original histories and policy measures.")
end

# Generate the reader only when run as a script.
if abspath(PROGRAM_FILE)==@__FILE__
    build_reader()
end
