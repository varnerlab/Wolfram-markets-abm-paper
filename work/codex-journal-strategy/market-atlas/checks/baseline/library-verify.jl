# Check the final portable files independently of reader navigation and reporting.
using CSV, DataFrames # index and complete exports
using Statistics, SHA, Base64 # independent growth checks and byte-for-byte plot verification
const LIB = "Baseline-Markets"

# Read every accepted file back from the offline set.
function validate_contents()
    readcsv(file) = CSV.read(joinpath(LIB,file),DataFrame;ntasks=1)
    t = readcsv("attempts.csv")
    x = readcsv("markets.csv")
    s = readcsv("settings.csv")
    r = readcsv("rates.csv")
    seen = readcsv("reviewed.csv")
    @assert allunique(x.seed) && allunique(t.seed) && allunique(x.price_digest)
    @assert Set(x.seed)==Set(t.seed[t.accepted])==Set(seen.seed)
    @assert nrow(x)==sum(r.passes)==sum(s.passes)
    @assert nrow(t)==sum(r.attempts)==sum(s.attempts)
    @assert all(iszero,x.failures) && all(x.accepted)
    @assert Set(basename.(x.path))==Set(readdir(joinpath(LIB,"paths")))
    @assert all(g->all(==(first(g.attempts)),g.attempts),groupby(s,:population))

    # Independently rebuild each within-session rate and verify the file's price digest.
    for row in eachrow(x)
        p = readcsv(row.path)
        @assert p.minute==1:2340 && p.session==cld.(p.minute,390) && p.minute_in_session==mod1.(p.minute,390)
        @assert bytes2hex(sha256(reinterpret(UInt8,p.price)))==row.price_digest
        @assert findall(ismissing,p.g_per_minute)==findall(ismissing,p.g_pct_per_minute)==collect(1:390:2340)
        g = vec(diff(log.(reshape(p.price,390,6));dims=1))
        @assert isapprox(g,collect(skipmissing(p.g_per_minute));atol=1e-10)
        @assert isapprox(100 .* g,collect(skipmissing(p.g_pct_per_minute));atol=1e-9)
        @assert isapprox(100std(g;corrected=false),row.sd)
        @assert last(p.covered)==row.covered && isapprox(mean(p.purchases.+p.sales),row.volume)
    end
    html = read(joinpath(LIB,"Library.html"),String)
    refs = [m.captures[1] for m in eachmatch(r"href=\"([^\"]+)\"",html)]
    @assert all(f->f=="#" || isfile(joinpath(LIB,f)),refs)
    visible = filter(r->r.seed in seen.seed[seen.visible],x)
    plots = collect(eachmatch(r"data:image/svg\+xml;base64,([A-Za-z0-9+/=]+)",html))
    @assert length(plots)==2nrow(visible)

    # Each pair of original plots must occur in the same order as its data file in the reader.
    for (j,row) in enumerate(eachrow(visible)), (k,prefix) in enumerate(("market","sessions"))
        image = read(joinpath("checks/baseline/panels","$prefix-$(row.seed).svg"))
        @assert base64decode(plots[2(j-1)+k].captures[1])==image
    end
    println("Verified ",nrow(t)," attempts, ",nrow(x)," distinct price paths, ",2334nrow(x),
        " one-minute growth rates and ",length(plots)," embedded figures.")
    println("Median qualifying growth rate SD in percent per minute ",median(x.sd))
    println("Minimum and maximum SD ",extrema(x.sd))
    println("Total empty minutes across all qualifying histories ",sum(x.empty_minutes))
end

# Require every check before distributing an updated collection.
if abspath(PROGRAM_FILE)==@__FILE__
    validate_contents()
end
