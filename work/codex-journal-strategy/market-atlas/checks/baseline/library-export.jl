# Recheck each stored history and create a portable set of qualified markets.
include("library-panels.jl")
using SHA # check that two different seeds never contribute the same sequence of closes
const COLLECTION = "Baseline-Markets"
const TEST_NAMES = [:excess_kurtosis,:signed1,:abs1,:abs10,:abs50,:signed_rmse,:abs_rmse]
const PUBLIC_COLUMNS = [:seed,:population,:limit,:graph,:social,:config,:reset,:inventory,:width,
    :budget,:method,:group,:case_index,TEST_NAMES...,:sd,:accepted,:mask,:failures,:empty_minutes,:covered,:volume]

# Preserve all 26 original minute columns and add the session clock and continuously compounded growth rates.
function bars(t)
    rate = Vector{Union{Missing,Float64}}(missing,nrow(t))
    day = cld.(t.minute,390)
    clock = mod1.(t.minute,390)

    # Leave the first close of every session blank so no price change crosses a session boundary.
    for j in eachindex(rate)
        clock[j]==1 && continue
        rate[j] = log(t.price[j]/t.price[j-1]) # elapsed time is exactly one minute
    end
    @assert count(ismissing,rate)==6 && length(collect(skipmissing(rate)))==2334
    return hcat(DataFrame(session=day,minute_in_session=clock,g_per_minute=rate,g_pct_per_minute=100 .* rate),t)
end

# Give every market a stable name based on its seed, independent of batch completion order.
function export_pass(row)
    @assert row.accepted && iszero(row.failures) && row.mask=="1111111"
    raw = CSV.read(row.output,DataFrame;ntasks=1)
    @assert size(raw)==(2340,26)
    id = string(row.seed)
    name = joinpath("paths","market-$id.csv.gz")
    file = joinpath(COLLECTION,name)
    digest = bytes2hex(sha256(reinterpret(UInt8,raw.price)))
    data = bars(raw)
    save_table(file,data)
    check = CSV.read(file,DataFrame;ntasks=1)
    @assert isequal(data,check)
    @assert isapprox(std(collect(skipmissing(check.g_pct_per_minute));corrected=false),row.sd)
    info = (;file=row.output,status="complete",id,exposure=row.budget/row.population)
    inspect_chart(merge(NamedTuple(row),info))
    return (;path=name,price_digest=digest)
end

# Use a shared vertical scale for six magnified sessions and the original price scale for each overview.
function review_pages(accepted)
    target = mkpath(joinpath(LIBRARY,"review"))

    # Keep a labeled row for each market. Do not write price figures for failed starts.
    for (page,group) in enumerate(Iterators.partition(1:nrow(accepted),5))
        sheet = IOBuffer()
        start_svg(sheet,"Review of qualifying prices","Full history at left, expanded sessions at right.",1620,330length(group))

        # Show the six sessions using the same input file and coordinates as the final dashboard.
        for (row,j) in enumerate(group)
            r = accepted[j,:]
            offset = 330*(row-1)
            price = CSV.read(r.output,DataFrame;ntasks=1,select=[:price]).price
            label(sheet,12,offset+22,"$j  ·  $(r.population)  ·  $(r.graph)  ·  $(r.seed)";size=17,weight=600)
            println(sheet,"""<svg x="0" y="$(offset+42)" width="765" height="228" viewBox="0 90 1200 324">""")
            draw_prices(sheet,price)
            println(sheet,"</svg>")
            sessions = reshape(price,390,6)
            lo,hi = extrema(price)

            # Draw three columns of two sessions, reading from left to right in each row.
            for d in 1:6
                left = 790+276*((d-1)%3)
                top = offset+27+151*((d-1)÷3)
                xs = [left+256*(i-1)/389 for i in 1:390]
                ys = [top+120*(hi-p)/(hi-lo) for p in sessions[:,d]]
                label(sheet,left,top-3,"Session $d";size=13,weight=500,colour=MUTED)
                segment(sheet,left,top+120,left+256,top+120,RULE,1)
                trace(sheet,xs,ys,TEAL;weight=1.3)
            end
            segment(sheet,0,offset+328,1620,offset+328,RULE,2)
        end
        finish_svg(sheet)
        write(joinpath(target,"page-$page.svg"),take!(sheet))
    end
end

# Separate uncached throughput measurements by population and by worker count.
function batch_speeds(log)
    records = NamedTuple[]

    # Only compare entire new batches at the same concurrency.
    for block in groupby(filter(:reused=>iszero,log),[:n,:workers])
        hours = sum(block.elapsed)/3600 # wall seconds of entire batches to elapsed hours
        passes = sum(block.passes)
        attempts = sum(block.attempts)
        push!(records,(;population=first(block.n),workers=first(block.workers),batches=nrow(block),
            attempts,passes,hours,attempts_per_hour=attempts/hours,passes_per_hour=passes/hours))
    end
    return sort(DataFrame(records),[:population,:workers])
end

# Keep one row per outcome. Rebuild each of the seven decisions from the original closes.
function export_library()
    t,log = recorded_batches()
    @assert !isempty(t)
    sort!(t,[:population,:case_index],rev=[true,false])
    mkpath(joinpath(COLLECTION,"paths"))

    # Verify ordering, unrounded decisions, activity and units independently of the sampling loop.
    for r in eachrow(t)
        @assert r.output==joinpath(library_folder(r),"$(r.seed).csv.gz")
        recomputed = verify_trial(r)
        @assert all(k->r[k]==recomputed[k],keys(recomputed))
    end
    accepted = filter(:accepted=>identity,t)
    @assert nrow(accepted)>0
    files = DataFrame([export_pass(r) for r in eachrow(accepted)])
    @assert allunique(files.price_digest) && allunique(files.path)
    index = hcat(select(accepted,PUBLIC_COLUMNS),files)
    save_table(joinpath(COLLECTION,"markets.csv"),index)
    save_table(joinpath(COLLECTION,"attempts.csv"),select(t,PUBLIC_COLUMNS))
    save_table(joinpath(COLLECTION,"timings.csv"),log)
    save_table(joinpath(COLLECTION,"rates.csv"),library_rates(t,log))
    save_table(joinpath(COLLECTION,"worker-rates.csv"),batch_speeds(log))
    summary = combine(groupby(t,[:population,:graph,:social]),nrow=>:attempts,:accepted=>sum=>:passes)
    save_table(joinpath(COLLECTION,"settings.csv"),summary)
    review_pages(accepted)
    println("Verified ",7nrow(t)," decisions and ",nrow(accepted)," distinct qualifying paths in ",nrow(t)," attempts.")
end

# The collection can be rebuilt from all completed and verified batches.
if abspath(PROGRAM_FILE)==@__FILE__
    export_library()
end
