# Collect all qualified histories in a separate directory while preserving both earlier study designs.
include("library-export.jl")

# Verify each archived price digest and all seven unrounded decisions before accepting any reuse.
function import_prior()
    pool = initial_pool()
    @assert isequal(pool,read_outcomes(joinpath(LIBRARY,"prior.csv")))
    mkpath(joinpath(COLLECTION,"paths"))

    # Preserve the exact original minute files and the two already reviewed plots.
    for r in eachrow(pool)
        raw = CSV.read(r.path,DataFrame;ntasks=1)
        @assert bytes2hex(sha256(reinterpret(UInt8,raw.price)))==r.price_digest
        s = score(observations(raw.price,1),REFERENCE)
        @assert s.accepted && all(k->isapprox(s[k],r[k];atol=1e-10),TEST_NAMES)
        @assert r.reset=="reverse" && r.width==0.375 && r.budget==512 && r.inventory==2000
        @assert r.limit==ACCESS[only(findall(==(r.population),POPS))]
        @assert any(c->c.config==r.config && c.graph==r.graph && c.social==r.social,BASE)
        name = "paths/market-$(r.seed).csv.gz" # use forward slashes for the offline viewer
        @assert r.path==r.collection*"/"*name
        cp(r.path,joinpath(COLLECTION,name);force=true)
        r.path = name
        source = r.collection=="Baseline-Markets" ? "baseline" : "library"

        # Each plot retains the same start number as the matching, reviewed raw file.
        for kind in ("market","sessions")
            file = "$kind-$(r.seed).svg"
            cp(joinpath("checks",source,"panels",file),joinpath(PANELS,file);force=true)
        end
    end
    println("Rechecked ",nrow(pool)," existing histories with both views.")
    return pool
end

# Include every supplemental attempt in the audit and retain the earliest planned passes per setting.
function assemble()
    pool = import_prior()
    t = read_outcomes(joinpath(LIBRARY,"attempts.csv"))
    @assert allunique(t.seed) && allunique(t.output)
    @assert isempty(intersect(t.seed,read_outcomes(joinpath(LIBRARY,"source","qualifying-markets.csv")).seed))
    q = quotas(pool,t)
    @assert nrow(q)==16 && all(iszero,q.needed)
    chosen = falses(nrow(t))

    # Verify every saved decision independently of the generator and its execution order.
    for r in eachrow(t)
        check = verify_trial(r)
        @assert all(k->check[k]==r[k],keys(check))
        @assert r.accepted==iszero(r.failures)==(r.mask=="1111111")
    end

    # The within-setting attempt number is independent of how quickly a simulation finished.
    for r in eachrow(q)
        ids = findall(i->t.population[i]==r.population && t.config[i]==r.config && t.accepted[i],1:nrow(t))
        sort!(ids;by=i->t.case_index[i])
        chosen[first(ids,25-r.prior)] .= true
    end
    fresh = t[chosen,:]
    @assert nrow(fresh)==56
    files = DataFrame([export_pass(r) for r in eachrow(fresh)])
    addition = hcat(select(fresh,PUBLIC_COLUMNS),files)
    addition.collection = fill("Supplement",nrow(addition))
    index = vcat(pool,addition;cols=:setequal)
    sort!(index,[:population,:graph,:collection,:case_index];rev=[true,false,false,false])
    index = select(index,[PUBLIC_COLUMNS;:path;:price_digest;:collection])
    @assert nrow(index)==400 && allunique(index.seed) && allunique(index.price_digest)
    @assert all(g->nrow(g)==100,groupby(index,:population)) && all(g->nrow(g)==25,groupby(index,[:population,:graph]))
    index.number = repeat(1:100,4) # visible position within population
    summary = combine(groupby(index,[:population,:graph,:social]),nrow=>:selected,
        :collection=>(v->count(==("Baseline-Markets"),v))=>:baseline,
        :collection=>(v->count(==("Market-Library"),v))=>:exploratory,
        :collection=>(v->count(==("Supplement"),v))=>:additional)
    @assert sum(summary.baseline)==253 && sum(summary.exploratory)==91 && sum(summary.additional)==56
    save_table(joinpath(COLLECTION,"settings.csv"),summary)
    save_table(joinpath(COLLECTION,"markets.csv"),index)
    supplemental = select(t,PUBLIC_COLUMNS)
    supplemental.selected = chosen
    save_table(joinpath(COLLECTION,"supplement.csv"),supplemental)
    cp("Baseline-Markets/rates.csv",joinpath(COLLECTION,"baseline-rates.csv");force=true)

    # Provide a directly usable list for each size in addition to the complete sampling frame.
    for g in groupby(index,:population)
        save_table(joinpath(COLLECTION,"markets-$(first(g.population)).csv"),g)
    end
    review_pages(fresh)
    save_table(joinpath(LIBRARY,"inspect.csv"),select(addition,:seed,:price_digest))
    println("Selected 56 of ",count(t.accepted)," supplemental passes in ",nrow(t)," attempts. Inspect 12 sheets.")
end

# A preliminary run only verifies the historical records during the long simulation.
if abspath(PROGRAM_FILE)==@__FILE__
    isempty(ARGS) ? assemble() : import_prior()
end
