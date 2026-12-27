# Build the qualified viewer from the two validated libraries and the reconstructed initial populations.
using CSV, DataFrames, SHA, Base64, Printf, Statistics, Serialization
const DIR = "checks/boltzmann"
readrows(f) = CSV.read(f,DataFrame;ntasks=1,stringtype=String)
const NAMES = Dict("grid"=>"Grid","preferential"=>"Preferential attachment","smallworld"=>"Small world","random"=>"Random")
commas(v) = reverse(join([join(a) for a in Iterators.partition(reverse(string(v)),3)],","))
fmt(v) = replace(@sprintf("%.4f",v),"-"=>"−")
const TARGETS = deserialize("checks/sampling/targets.jls")[1]

# Independently check the seven metrics for each file that the viewer can display.
function recheck(r)
    t = readrows(r.path)
    @assert t.minute==1:2340 && bytes2hex(sha256(reinterpret(UInt8,t.price)))==r.price_digest
    g = diff(log.(reshape(t.price,390,6));dims=1) # one minute between successive closes
    @assert vec(g)≈collect(skipmissing(t.g_per_minute))
    y = g.-mean(g)
    kurt = mean(y.^4)/mean(y.^2)^2-3

    # Pool only pairs that remain in the same session at each lag.
    function acf(v)
        u = v.-mean(v)
        s = mean(abs2,u)
        return [sum(u[i,d]*u[i+k,d] for d in 1:6 for i in 1:389-k)/(6*(389-k)*s) for k in 1:50]
    end
    s,a = acf(g),acf(abs.(g))
    anchors = [kurt,s[1],a[1],a[10],a[50]]
    errors = [sqrt(mean(abs2,s.-TARGETS.curves.signed)),sqrt(mean(abs2,a.-TARGETS.curves.absolute))]
    @assert all(TARGETS.bounds[:,1].<=anchors.<=TARGETS.bounds[:,3]) && all(errors.<=TARGETS.tolerance)
    @assert isapprox([anchors;errors],[r.excess_kurtosis,r.signed1,r.abs1,r.abs10,r.abs50,r.signed_rmse,r.abs_rmse];atol=1e-10)
end

# Match both local panels byte for byte with the originals that received visual review.
function reviewed(t)
    for (name,folder) in (("Baseline-Markets","baseline"),("Market-Library","library"))
        approved = readrows(joinpath(name,"reviewed.csv"))
        list = readrows(joinpath(name,"markets.csv"))
        @assert all(approved.visible) && allunique(approved.seed)
        @assert Set(zip(approved.seed,approved.price_digest))==Set(zip(list.seed,list.price_digest))
        html = read(joinpath(name,"Library.html"),String)
        embedded = collect(eachmatch(r"data:image/svg\+xml;base64,([A-Za-z0-9+/=]+)",html))
        @assert length(embedded)==2nrow(list)
        @assert Set(t.seed[t.collection.==name])==Set(list.seed)

        # The first panel includes the price and growth statistics. The second covers all six sessions.
        for (i,row) in enumerate(eachrow(list)), (k,prefix) in enumerate(("market","sessions"))
            file = joinpath("checks",folder,"panels","$prefix-$(row.seed).svg")
            @assert base64decode(embedded[2(i-1)+k].captures[1])==read(file)
        end
    end
end

# Store only precomputed labels in the page. Browser controls select a row and approved images.
function records(t)
    io = IOBuffer()

    # Each record links the original minute data and the exact same market's founder statistics.
    for r in eachrow(t)
        recheck(r)
        label = r.social==0 ? "Neutral" : "Contrarian"
        dir = r.sample=="baseline" ? "baseline" : "library"
        source = r.sample=="baseline" ? "Balanced baseline" : "Earlier exploration"
        graph = NAMES[r.graph]
        id = r.seed
        println(io,"""<template data-id="$id" data-pop="$(r.population)" data-graph="$(r.graph)" data-set="$(r.sample)" data-dir="$dir" data-path="$(r.path)">""")
        println(io,"""<div class="strip"><strong>$(commas(r.population)) investors · $graph · $label</strong><span>$source · Start $id</span></div>""")
        println(io,"""<div class="cards"><div>Policy preference J<b>$(jlabel(r.social))</b></div><div>Entropy at entry<b>$(fmt(r.theory_H)) nats</b></div><div>Mean energy<b>$(fmt(r.mean_E))</b></div><div>Distinct policies<b>$(commas(r.unique_count))</b></div></div>""")
        println(io,"""<p class="fine">$(commas(r.limit)) seats can consult neighbors. Their initial policies have mean alignment $(fmt(r.listener_A)). The entire starting population has empirical entropy $(fmt(r.sample_H)) nats.</p></template>""")
    end
    return String(take!(io))
end
jlabel(j) = j==0 ? "0" : "−0.75"

# Plot a separate point for each of the two comparisons in every matched start.
function volumeplot()
    t = filter(:k=>==("volume"),readrows(joinpath(DIR,"by-start.csv")))
    @assert nrow(t)==32 && allunique(t.seed)
    io = IOBuffer()
    println(io,"""<svg viewBox="0 0 920 297" role="img" aria-label="Trades per minute relative to neutral, by graph and preference">""")
    diff = [t.contrarian-t.neutral t.following-t.neutral]
    lo,hi = 100floor(minimum(diff)/100),100ceil(maximum(diff)/100)
    x(v) = 190+691*(v-lo)/(hi-lo)
    txt(a,b,s;align="middle",color="#1a344c",size=14) = println(io,"""<text x="$a" y="$b" font-size="$size" text-anchor="$align" fill="$color">$s</text>""")

    # Zero marks unchanged volume. All graphs use the same horizontal scale.
    for q in lo:100:hi
        color = q==0 ? "#223e54" : "#d6e0e4"
        println(io,"""<path d="M$(x(q)) 12 V235" stroke="$color" stroke-width="1.3"/>""")
        txt(x(q),255,replace(string(Int(q)),"-"=>"−"))
    end

    # Separate directions vertically and allow repeated values to remain individually visible.
    for (i,g) in enumerate(("grid","smallworld","preferential","random"))
        rows = findall(==(g),t.graph)
        @assert length(rows)==8
        y = 38+56(i-1)
        txt(2,y+5,NAMES[g];align="start")
        println(io,"""<path d="M190 $y H881" stroke="#e1e8ea"/>""")

        # Pair dots from the same start by the small vertical offsets within each network.
        for (j,index) in enumerate(rows), (k,color) in enumerate(("#b34522","#1164a2"))
            v = diff[index,k]
            yy = y+(k==1 ? -12 : 12)+2.5(j-4.5)
            println(io,"""<circle cx="$(x(v))" cy="$yy" r="4.3" fill="$color" stroke="#fff" stroke-width="0.8"><title>Start $(t.seed[index]) · $(fmt(v)) trades per minute</title></circle>""")
        end
    end
    txt(535,286,"Change in trades per minute relative to the neutral market";size=16)
    println(io,"</svg>")
    return String(take!(io))
end

# Populate each table from the archived labels and the verified, precomputed statistics.
function main()
    base = readrows(joinpath(DIR,"qualified.csv"))
    index = readrows("qualifying-markets.csv")
    t = innerjoin(base,select(index,:seed,:path,:price_digest,:collection);on=:seed,validate=(true,true))
    @assert nrow(t)==362 && all(t.accepted) && allunique(t.price_digest)
    sort!(t,[order(:population,rev=true),:sample,:case_index])
    reviewed(t)
    html = read(joinpath(DIR,"viewer.html"),String)
    html = replace(html,"@@RECORDS@@"=>records(t),"@@PLOT@@"=>volumeplot())
    @assert count("<template ",html)==362 && !occursin("@@",html)
    write("BOLTZMANN.html",html)
    println("Validated all seven measurements, 724 reviewed panels and ",nrow(t)," linked histories.")
end
main()
