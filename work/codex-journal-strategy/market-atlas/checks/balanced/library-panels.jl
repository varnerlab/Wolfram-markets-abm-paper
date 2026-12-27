# Plot the minute closes and growth rate statistics from the same qualifying six-session history.
include("run.jl")
const FOLDER_L = LIBRARY
const PANELS = joinpath(FOLDER_L,"panels")
mkpath(PANELS)

# Share colors, shapes and lettering across the exploratory figures.
using CSV, DataFrames, Serialization # stored market histories and SPY reference curves
using Statistics, Printf # medians and axis labels
const INK = "#142d42"
const MUTED = "#496276"
const TEAL = "#007772"
const AMBER = "#b5491e"
const RULE = "#dce5e9"

# Keep every chart portable as a standalone SVG and as an inline figure.
function start_svg(io, title, description, w, h)
    println(io,"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $w $h" role="img" aria-label="$title" width="$w" height="$h">
    <title>$title</title><desc>$description</desc>
    <rect width="$w" height="$h" fill="#fff"/>
    <g font-family="Helvetica Neue,Arial,sans-serif" fill="$INK">""")
end

# Close the shared drawing group and the SVG document.
finish_svg(io) = println(io,"</g></svg>")
num(x) = round(x;digits=2)

# Position text on the same coordinate grid as the plotted values.
function label(io,x,y,s;size=16,colour=INK,weight=400,anchor="start")
    println(io,"""<text x="$(num(x))" y="$(num(y))" fill="$colour" font-size="$size" font-weight="$weight" text-anchor="$anchor">$s</text>""")
end

# Draw axes and reference lines at the requested stroke width.
function segment(io,x,y,u,v,c,w)
    println(io,"""<line x1="$(num(x))" y1="$(num(y))" x2="$(num(u))" y2="$(num(v))" stroke="$c" stroke-width="$w"/>""")
end

# Outline individual data points for visibility on a shared axis.
function marker(io,x,y,c)
    println(io,"""<circle cx="$(num(x))" cy="$(num(y))" r="4.8" fill="$c" stroke="white" stroke-width="1.3"/>""")
end


# Use a shared stroke style and retain every lag without smoothing.
function trace(io,x,y,colour;weight=3)
    points = join([string(num(a),",",num(b)) for (a,b) in zip(x,y)]," ")
    println(io,"""<polyline points="$points" fill="none" stroke="$colour" stroke-width="$weight" stroke-linejoin="round" stroke-linecap="round"/>""")
end


# Keep the original minute references fixed across all eligible examples.
const REF = deserialize(TARGET_FILE)[1]
const SIGNED = (SPY=REF.curves.signed,)
const ABSOLUTE = (SPY=REF.curves.absolute,)
const GRAPHS = Dict("grid"=>"Grid","random"=>"Random","smallworld"=>"Small world","preferential"=>"Preferential attachment")
const BIAS = Dict(-0.75=>"opposing bias",0.0=>"no social bias",0.75=>"following bias")

# Inspect each session on an expanded time axis without stitching overnight growth rates together.
function session_check(io,a)
    prices = reshape(a.price,390,6)
    start_svg(io,"Minute inspection","Every recorded minute, with the same vertical scale across days.",1120,620)
    hi = maximum(prices)
    lo = minimum(prices)

    # Keep the full observed range on the same scale across all six sessions.
    for day in 1:6
        x(i) = 36+550*((day-1)%2)+500*(i-1)/389
        y(p) = 43+198*((day-1)÷2)+141*(hi-p)/(hi-lo)
        label(io,x(1),y(hi)-12,"Session $day";size=16,weight=600)
        segment(io,x(1),y(lo),x(390),y(lo),RULE,1)
        trace(io,x.(1:390),y.(prices[:,day]),TEAL;weight=1.5)
    end
    finish_svg(io)
end

# Draw six unconnected paths with one point per minute close and no rescaling of prices.
function draw_prices(io,price)
    prices = reshape(price,390,6)
    low,high = extrema(prices)
    @assert 0<low<high && all(isfinite,prices)

    # Choose five equal tick intervals that cover the entire range above zero.
    step = 10ceil(high/50) # use round multiples of ten in model price units
    y(p) = 364-222p/(5step)
    label(io,42,116,"Last trade price";size=22,weight=700)
    label(io,1141,116,"2,340 one-minute closes  ·  Original price units";size=17,colour=MUTED,anchor="end")

    # Retain a shared vertical scale for all six sessions of this draw.
    for tick in 0:step:5step
        segment(io,82,y(tick),1141,y(tick),RULE,1)
        label(io,68,y(tick)+5,string(Int(tick));anchor="end",size=16,colour=MUTED)
    end

    # Leave a small gap between sessions so that overnight changes never appear as trades.
    for day in 1:6
        left = 82+178*(day-1) # each 169-unit session is followed by a nine-unit gap
        x(i) = left+169*(i-1)/389 # the first and last closes span 389 intervals
        label(io,x(195.5),390,"Session $day";size=16,weight=500,anchor="middle",colour=MUTED)

        # Center a faint divider in each gap.
        if day>1
            segment(io,left-4.5,142,left-4.5,364,RULE,1)
        end
        trace(io,x.(1:390),y.(prices[:,day]),TEAL;weight=1.45)
    end
end

# Compare the growth rate density with a normal distribution at the same mean and variance.
function draw_density(io,a)
    g = vec(a.g)
    mu = mean(g)
    sd = std(g;corrected=false)
    span = 2ceil(maximum(abs,g)/2)
    edges = range(-span,span;length=97)
    bins = zeros(Int,96)

    # Retain the most extreme observation even when it equals the last bin edge.
    for v in g
        bins[clamp(searchsortedlast(edges,v),1,96)] += 1
    end
    density = bins./(length(g)*step(edges))
    @assert sum(bins)==2334 && isapprox(sum(density)*step(edges),1)
    normal(v) = exp(-0.5*((v-mu)/sd)^2)/(sd*sqrt(2pi))
    peak = 0.04ceil(max(maximum(density),normal(mu))/0.04)
    x(v) = 903+238v/span
    y(v) = 378-214v/peak
    label(io,665,112,"Log growth rate density";size=22,weight=700)
    label(io,665,143,@sprintf("Excess kurtosis   %.2f",a.row.excess_kurtosis);size=17,colour=TEAL,weight=700)
    segment(io,948,137,980,137,AMBER,3)
    label(io,991,143,"Fitted normal";colour=AMBER,weight=600,size=16)

    # Show the probability density per percentage point.
    for tick in range(0,peak;length=5)
        segment(io,665,y(tick),1141,y(tick),RULE,1)
        label(io,655,y(tick)+5,@sprintf("%.2f",tick);anchor="end",colour=MUTED,size=15)
    end

    # Keep the complete empirical histogram behind the fitted curve.
    for i in eachindex(bins)
        top = y(density[i])
        println(io,"""<rect x="$(x(edges[i]))" y="$top" width="$(476/96-0.35)" height="$(378-top)" fill="$TEAL" opacity=".86"/>""")
    end
    line = range(-span,span;length=601)
    trace(io,x.(line),y.(normal.(line)),AMBER;weight=2.6)

    # Label the growth rate axis in percent per minute.
    for tick in range(-span,span;length=5)
        label(io,x(tick),403,replace(@sprintf("%g",tick),"-"=>"−");size=15,anchor="middle",colour=MUTED)
    end
    label(io,903,432,"Growth rate (% per minute)";anchor="middle",weight=600)
end

# Compare both 100-lag profiles with the SPY median over the 50 common lags.
function draw_lags(io,a)
    lags = 1:100
    bands = 1.96 ./ sqrt.(6 .* (389 .- lags)) # pointwise normal reference by within-session pair count

    # Use a dedicated scale for signed growth rates so small correlations remain visible.
    for (k,left) in enumerate((82,665))
        signed = k==1
        vals = signed ? a.lags.signed : a.lags.absolute
        ref = signed ? SIGNED.SPY : ABSOLUTE.SPY
        lo,hi = extrema([vals;ref])
        bottom = min(signed ? -0.15 : -0.10,floor(20lo)/20)
        top = max(signed ? 0.15 : 0.35,ceil(20hi)/20)
        ticks = (round(Int,20bottom):round(Int,20top))./20 # intervals of 0.05
        @assert all(v->first(ticks)<=v<=last(ticks),[vals;ref])
        x(lag) = left+4.76lag
        y(v) = 737-202*(v-first(ticks))/(last(ticks)-first(ticks))
        label(io,left,488,signed ? "Signed growth rate autocorrelation" : "Absolute growth rate autocorrelation";size=21,weight=700)
        segment(io,left,512,left+24,512,TEAL,3)
        label(io,left+32,518,"Simulation";size=15,weight=600,colour=TEAL)
        segment(io,left+153,512,left+178,512,AMBER,3)
        label(io,left+186,518,"SPY median, lags 1–50";size=15,weight=600,colour=AMBER)

        # Trace the upper edge forward and the lower edge backward to close the band.
        points = join([string(num(x(j)),",",num(y(d*bands[j]))) for d in (1,-1)
            for j in (d==1 ? lags : reverse(lags))]," ")
        println(io,"""<polygon points="$points" fill="#dae5ed"/>""")

        # Include the full interval around zero without clipping negative observations.
        for tick in ticks
            segment(io,left,y(tick),left+476,y(tick),tick==0 ? MUTED : RULE,1)
            label(io,left-10,y(tick)+5,replace(@sprintf("%.2f",tick),"-"=>"−");size=15,anchor="end",colour=MUTED)
        end

        # Show each individual lag as a vertical stem and the empirical median as a line.
        for lag in lags
            segment(io,x(lag),y(0),x(lag),y(vals[lag]),TEAL,2.1)
        end
        trace(io,x.(1:50),y.(ref),AMBER;weight=2.3)

        # Each lag represents a whole minute within a trading session.
        for tick in 0:20:100
            label(io,x(tick),762,string(tick);anchor="middle",size=15,colour=MUTED)
        end
        label(io,x(50),793,"Lag in minutes";weight=600,anchor="middle")
    end
    label(io,32,835,"Shading gives an approximate pointwise 95% interval around zero under independence. The vertical scales differ.";size=16,colour=MUTED)
end


# Compare all five individual statistics at the same precision across screens.
function display_checks(io,r)
    label(io,42,112,"One-minute growth rate statistics";size=22,weight=700)
    labels = ["Excess kurtosis","Signed at 1 min","Absolute at 1 min","Absolute at 10 min","Absolute at 50 min"]
    label(io,360,158,"Market";size=17,anchor="end",weight=600)
    label(io,580,158,"SPY middle 80%";size=17,anchor="end",weight=600)

    # Each unrounded observation has to be in range before printing.
    for (j,k) in enumerate(ANCHORS)
        lo,mid,hi = REF.bounds[j,:]
        @assert lo<=r[k]<=hi
        fmt(x) = replace(j==1 ? @sprintf("%.2f",x) : @sprintf("%.3f",abs(x)<0.0005 ? 0.0 : x),"-"=>"−")
        y = 163+43j
        segment(io,42,y-27,580,y-27,RULE,1)
        label(io,42,y,labels[j];size=17)
        label(io,360,y,fmt(r[k]);anchor="end",colour=TEAL,size=18,weight=650)
        label(io,580,y,fmt(lo)*" to "*fmt(hi);anchor="end",size=17)
    end
    label(io,42,425,"Both 50-lag curves also pass.";size=18,weight=600,colour=TEAL)
end

# Recompute the full signed and absolute profiles, including fifty extra lags for inspection.
function gallery(io,r)

    # Verify minute order, market identity and the random start before drawing any path.
    t = CSV.read(r.file,DataFrame;ntasks=1)
    @assert t.minute==1:2340 && r.population==2r.side^2 && isfile(r.file)
    @assert normpath(r.file)==normpath(joinpath(library_folder(r),"$(r.seed).csv.gz")) && all(0 .<= t.covered .<= r.population)
    @assert r.fixed && r.budget==512 && r.inventory==2000 && r.width==0.375 && r.reset=="reverse"
    price = t.price

    # Check every unrounded target from the same closes used in the price graph.
    g = 100 .* diff(log.(permutedims(reshape(price,390,6)));dims=2) # log growth rates in percent
    result = score(observations(price,1),REF)
    @assert r.accepted && result.accepted && isapprox(result.D,r.D;atol=1e-10)
    @assert r.status=="complete" && all(k->isapprox(r[k],getproperty(result,k);atol=1e-10),ANCHORS)
    lags = (signed=[withinacf(g,j) for j in 1:100],absolute=[withinacf(abs.(g),j) for j in 1:100])
    a = (;g,row=r,lags)

    # Place the price directly above the existing growth rate panels.
    amount = replace(string(r.population),r"(?<=\d)(?=\d{3}$)"=>",") # thousands separator
    access = replace(string(r.limit),r"(?<=\d)(?=\d{3}$)"=>",")*" fixed listening seats"
    title = "$amount investors   ·   $(GRAPHS[r.graph]) network   ·   $access"
    response = r.reset=="reverse" ? "Reverse after a fill" : "Stay or reverse after a fill"
    clock = r.exposure==1 ? "Original news probability" : "Direct news probability × 1/$(round(Int,1/r.exposure))"
    sub = "$(uppercasefirst(BIAS[r.social]))   ·   $response   ·   $clock   ·   2,000 shares per dealer   ·   Start $(r.seed)"
    start_svg(io,title,sub,1200,1180)
    label(io,32,40,title;size=25,weight=700)
    label(io,32,72,sub;size=16,colour=MUTED)
    draw_prices(io,price)
    println(io,"""<g transform="translate(0 318)">""")
    display_checks(io,r)
    draw_density(io,a)
    draw_lags(io,a)
    println(io,"</g>")
    finish_svg(io)

    # Save a second view with an expanded time axis for visual inspection.
    write(joinpath(PANELS,"sessions-$(r.id).svg"),sprint(out->session_check(out,(;price))))
end


# Save candidate charts by full market identity and verify every minute coordinate.
function inspect_chart(r)
    svg = sprint(io->gallery(io,r))
    prices = CSV.read(r.file,DataFrame;ntasks=1).price
    limit = 50ceil(maximum(prices)/50)
    sessions = collect(eachmatch(r"<polyline points=\"([^\"]+)\"",svg))[1:6]

    # Verify time and price with the same two-decimal resolution as the rendered coordinates.
    for (day,line) in enumerate(sessions)
        points = split(line.captures[1])
        @assert length(points)==390

        # Each point must come from its own close and its own session.
        for (minute,point) in enumerate(points)
            x,y = parse.(Float64,split(point,","))
            i = (day-1)*390+minute # row in the six-session record
            @assert abs(x-(82+178*(day-1)+169*(minute-1)/389))<0.005001
            @assert abs(y-(364-222*prices[i]/limit))<0.005001
        end
    end
    write(joinpath(PANELS,"market-$(r.id).svg"),svg)

end
