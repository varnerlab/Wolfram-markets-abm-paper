# Rebuild the seven statistics, file identities, group counts and plot coordinates from the portable files.
using CSV, DataFrames, SHA, Base64, Statistics, Dates
const ROOT = "Markets-400"
const SCREEN = [:excess_kurtosis,:signed1,:abs1,:abs10,:abs50,:signed_rmse,:abs_rmse]
loadfile(f) = CSV.read(joinpath(ROOT,f),DataFrame;ntasks=1,stringtype=String)

# Independently calculate each within-session lag on all available pairs.
function lag_profile(v)
    x = v.-mean(v)
    variance = mean(abs2,x)
    @assert size(x)==(389,6) && variance>0
    return [sum(x[i,j]*x[i+k,j] for j in 1:6 for i in 1:389-k)/(6*(389-k)*variance) for k in 1:50]
end

# Test every price, growth rate, fitted statistic and execution count.
function verify_record(row,bounds,curves,limits)
    data = loadfile(row.path)
    @assert data.minute==1:2340 && data.session==cld.(data.minute,390) && data.minute_in_session==mod1.(data.minute,390)
    @assert all(isfinite,data.price) && all(>(0),data.price) && bytes2hex(sha256(reinterpret(UInt8,data.price)))==row.price_digest
    @assert findall(ismissing,data.g_per_minute)==findall(ismissing,data.g_pct_per_minute)==collect(1:390:2340)
    g = diff(log.(reshape(data.price,390,6));dims=1) # one minute between closes, separately per session
    @assert isapprox(vec(g),collect(skipmissing(data.g_per_minute));atol=1e-10)
    @assert isapprox(vec(100g),collect(skipmissing(data.g_pct_per_minute));atol=1e-9)
    @assert isapprox(100std(g;corrected=false),row.sd)
    v = g.-mean(g)
    kurtosis = mean(v.^4)/mean(v.^2)^2-3
    s,a = lag_profile(g),lag_profile(abs.(g))
    anchors = [kurtosis,s[1],a[1],a[10],a[50]]
    errors = [sqrt(mean(abs2,s.-curves.signed)),sqrt(mean(abs2,a.-curves.absolute))]
    @assert isapprox([anchors;errors],[row[k] for k in SCREEN];atol=1e-9,rtol=1e-10)
    @assert all(bounds.p10.<=anchors.<=bounds.p90) && all(errors.<=limits.maximum_rmse)
    trades = data.purchases.+data.sales
    @assert trades==data.first_fills+data.rapid+data.later
    @assert data.purchases-data.sales==data.first_net+data.rapid_net+data.later_net
    @assert all(data.trading.<=trades.<=60 .*data.trading)
    @assert last(data.covered)==row.covered && count(iszero,trades)==row.empty_minutes
    @assert isapprox(mean(trades),row.volume)
    return data.price
end

# Test that every plotted coordinate corresponds to its close and the proper session.
function check_panel(svg,detail,price)
    lines = collect(eachmatch(r"<polyline points=\"([^\"]+)\"",svg))[1:6]
    lo,hi = extrema(price)
    cap = 50ceil(hi/50)

    # Both charts contain exactly 390 price points per session, in six uninterrupted lines.
    for (day,line) in enumerate(lines)
        points = split(line.captures[1])
        @assert length(points)==390

        # Recompute axis coordinates to the two decimal places used in the SVG.
        for (j,point) in enumerate(points)
            p = price[(day-1)*390+j]
            x,y = parse.(Float64,split(point,","))
            u = detail ? 36+550*((day-1)%2)+500*(j-1)/389 : 82+178*(day-1)+169*(j-1)/389
            v = detail ? 43+198*((day-1)÷2)+141*(hi-p)/(hi-lo) : 364-222p/cap
            @assert abs(x-u)<0.00501 && abs(y-v)<0.00501
        end
    end
end

# Check the exported index and all links in the actual reader.
function verify()
    t = loadfile("markets.csv")
    r = loadfile("reviewed.csv")
    b = loadfile("spy-bounds.csv")
    c = loadfile("spy-curves.csv")
    l = loadfile("spy-curve-limits.csv")
    full = loadfile("attempts.csv")
    extra = loadfile("supplement.csv")
    summary = loadfile("screening.csv")
    @assert b.metric==String.(SCREEN[1:5]) && l.statistic==String.(SCREEN[6:7]) && c.lag_minutes==1:50
    @assert nrow(t)==400 && allunique(t.seed) && allunique(t.price_digest) && allunique(t.path)
    @assert all(t.accepted) && all(==("1111111"),string.(t.mask)) && all(iszero,t.failures)
    @assert t.seed==r.seed && r.price_digest==t.price_digest && all(r.visible)
    @assert Set(t.seed)==Set(full.seed[full.selected]) && allunique(full.seed)
    @assert nrow(full)==2912+nrow(extra)==sum(summary.attempts)
    @assert count(full.accepted)==sum(summary.qualified) && count(full.selected)==sum(summary.selected)==400
    @assert count(extra.selected)==56 && all(extra.accepted[extra.selected])
    @assert Set(basename.(t.path))==Set(readdir(joinpath(ROOT,"paths")))
    @assert Set(t.population)==Set([8192,32768,131072,524288])
    @assert length(groupby(t,[:population,:graph]))==16 && all(g->nrow(g)==25,groupby(t,[:population,:graph]))
    @assert all(t.reset.=="reverse") && all(t.inventory.==2000) && all(t.width.==0.375)
    @assert all(t.social.==ifelse.(in.(t.graph,Ref(["grid","preferential"])),-0.75,0.0))

    # Compare the five displayed medians against the underlying market records.
    medians = loadfile("medians.csv")
    @assert nrow(medians)==4 && all(medians.markets.==100)

    # Rebuild one population at a time.
    for row in eachrow(medians)
        selected = t[t.population.==row.population,:]
        @assert nrow(selected)==100 && all(k->median(selected[!,k])==row[k],SCREEN[1:5])
    end

    # Each size-specific file must be a faithful slice of the full collection.
    for g in groupby(t,:population)
        @assert nrow(g)==100 && g.number==1:100
        @assert isequal(g,loadfile("markets-$(g.population[1]).csv"))
    end
    html = read(joinpath(ROOT,"Library.html"),String)
    links = [m.captures[1] for m in eachmatch(r"href=\"([^\"]+)\"",html)]
    @assert all(p->p=="#" || isfile(joinpath(ROOT,p)),links)
    @assert [m.captures[1] for m in eachmatch(r"file:\"([^\"]+)\"",html)]==t.path
    @assert [parse(Int,m.captures[1]) for m in eachmatch(r"seed:\"(\d+)\"",html)]==t.seed
    plots = collect(eachmatch(r"data:image/svg\+xml;base64,([A-Za-z0-9+/=]+)",html))
    @assert length(plots)==800

    # The embedded charts must match the reviewed panels for the exact start.
    for (i,row) in enumerate(eachrow(t))
        values = verify_record(row,b,c,l)

        # Check overview and magnified session charts independently of the gallery code.
        for (k,prefix) in enumerate(("market","sessions"))
            bytes = base64decode(plots[2(i-1)+k].captures[1])
            @assert bytes==read(joinpath("checks/balanced/panels","$prefix-$(row.seed).svg"))
            check_panel(String(bytes),k==2,values)
        end
    end
    println("Verified all 400 unique markets, 16 groups of 25, 933,600 growth rates, 2,800 SPY decisions and 800 panels.")
    println("Verified ",nrow(full)," attempts and ",count(extra.accepted)," passes among ",nrow(extra)," new histories.")
    println("Growth standard deviation in percent per minute ",median(t.sd)," median and range ",extrema(t.sd))
    println("Total empty minutes ",sum(t.empty_minutes))
end

# Verify the release from the atlas folder while the original review panels are available.
if abspath(PROGRAM_FILE)==@__FILE__
    verify()
end
