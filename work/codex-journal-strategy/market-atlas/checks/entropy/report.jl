# Build a single self-contained local page from the recorded attempts and exact enumeration.
include("figures.jl")
readframe(name) = CSV.read(joinpath(OUT,name*".csv"),DataFrame;ntasks=1,stringtype=String)
const MAINEFFECTS = readframe("effects")
const CHANGE = readframe("memory/effects")
const LIVE = readframe("measured")
const CURVES = readframe("memory/curves")
const FIX = readframe("failures")
const FRESH = readframe("memory/failures")
const METRICS = [("abs10","Absolute growth at 10 min"),("abs1","Absolute growth at 1 min"),
    ("abs50","Absolute growth at 50 min"),("signed1","Signed growth at 1 min"),
    ("excess_kurtosis","Excess kurtosis"),("seats","Trading seats per minute"),("volume","Trades per minute")]
const SPY = CSV.read("checks/sampling/bounds-1min.csv",DataFrame;ntasks=1)
# Display a small set of partial refresh probabilities for the solved investor only.
function law_table()
    t = readframe("memory-law")
    rows = String[]

    # Keep finite-horizon endpoint probabilities distinct from eventual ones.
    for v in eachrow(t)
        (v.j==0.75 && v.r in (0.0,0.001,0.01,0.05,0.1,1.0)) || continue
        wait = isfinite(v.wait) ? @sprintf("%.1f",v.wait) : "Infinite"
        endpoint = v.by60>0.99999 ? "&gt;99.99%" : pct(v.by60)
        push!(rows,"<tr><td>$(pct(v.r))</td><td>$(fmt(abs(v.rate)))</td><td>$endpoint</td><td>$wait</td></tr>")
    end
    return """<div class="tablewrap"><table><tr><th>Redraw chance</th><th>Nats per repeat</th><th>Endpoint by 1 min</th><th>Mean wait in seconds</th></tr>$(join(rows))</table></div>"""
end
metric(table,k) = only(eachrow(filter(:key=>==(k),table)))
mem(k;arm="average") = metric(filter(:arm=>==(arm),CHANGE),k)
mainval(k) = metric(MAINEFFECTS,k)
number(k,v) = k in ("seats","volume") ? string(round(Int,v)) : fmt(v)
ci(e) = "$(signed(e.lo)) to $(signed(e.hi))"

# Separate levels and contrasts so the denominator and the direction of every change are explicit.
function metric_table(memory)
    header = memory ? ["Fixed","Redrawn","Change","95% interval for change"] :
        ["Contrarian","Neutral","Following","SPY median"]
    rows = String[]

    # Growth statistics are calculated per market before averaging. No SPY comparison exists for simulated trades.
    for (key,name) in METRICS
        !memory && key=="seats" && continue

        # Trade counts are easier to read at the nearest whole trade.
        if memory
            e = mem(key)
            pretty(v) = key in ("seats","volume") ? string(round(Int,v)) : replace(@sprintf("%+.4f",v),"-"=>"−")
            cells = [number(key,e.fixed),number(key,e.redraw),pretty(e.change),pretty(e.lo)*" to "*pretty(e.hi)]
        else
            e = mainval(key)
            spy = key=="volume" ? "—" : fmt(only(SPY.median[SPY.metric.==key]))
            cells = [number(key,v) for v in (e.contrarian,e.neutral,e.following)]
            push!(cells,spy)
        end
        cls = key=="abs10" ? "bold" : ""
        push!(rows,"""<tr class="$cls"><td>$name</td><td>$(join(cells,"</td><td>"))</td></tr>""")
    end
    return """<div class="tablewrap"><table><thead><tr><th>Measure</th><th>$(join(header,"</th><th>"))</th></tr></thead><tbody>$(join(rows))</tbody></table></div>"""
end

# Attribute every failed test to its arm, keeping overlapping failures in their own columns.
function failure_table()
    rows = String[]

    # Include the zero-access control and both extra comparison groups separately.
    for (t,kind) in ((FIX,"Fixed"),(FRESH,"Redrawn")), r in eachrow(t)
        group = r.listeners==0 ? "No access" : kind
        vals = [r[k] for k in (:excess_kurtosis,:signed1,:abs1,:abs10,:abs50,:signed_curve,:absolute_curve)]
        push!(rows,"<tr><td>$group · $(r.arm)</td><td>$(r.passes)/$(r.n)</td><td>$(join(vals,"</td><td>"))</td></tr>")
    end
    return """<div class="tablewrap"><table><tr><th>Condition</th><th>Passed</th><th>Kurt.</th><th>Signed 1</th><th>Abs. 1</th><th>Abs. 10</th><th>Abs. 50</th><th>Signed curve</th><th>Abs. curve</th></tr>$(join(rows))</table></div>"""
end

# Use one visible panel at a time. The interactive control only selects values calculated here.
function build()
    d = density()
    io = IOBuffer()

    # Each position uses the exact founder distribution over alignment classes.
    for (i,j) in enumerate(JGRID)
        hidden = j==0.75 ? "" : "hidden"
        js = replace(@sprintf("%+.2f",j),"-"=>"−","+0.00"=>"0.00")
        println(io,"""<div class="panel" data-j="$js" $hidden>$(founder_panel(d,j))</div>""")
    end
    effect = mem("abs10")
    @assert effect.change≈only(CURVES.change[(CURVES.kind.=="absolute").&(CURVES.k.==10)])
    replacements = Dict("LAW"=>law_table(),"STYLE"=>read(joinpath(OUT,"report.css"),String),"PANELS"=>String(take!(io)),
        "MIRRORTABLE"=>metric_table(false),"MEMTABLE"=>metric_table(true),"CHECKS"=>failure_table(),
        "PAIRS"=>paired_plot(LIVE),"LAGS"=>response_plot(CURVES))
    html = read(joinpath(OUT,"template.html"),String)

    # Fail if a panel or a figure was lost during assembly.
    for (k,v) in replacements
        token = "@@"*k*"@@"
        @assert count(token,html)==1
        html = replace(html,token=>v)
    end
    @assert !occursin("@@",html) && count("class=\"panel\"",html)==61
    write("POLICY-ENTROPY.html",html)
end
build()
