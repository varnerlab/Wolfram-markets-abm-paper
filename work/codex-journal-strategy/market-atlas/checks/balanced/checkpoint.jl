# Prepare private review sheets for new numerical passes, retaining the predetermined order within each setting.
include("library-export.jl")

# Select the first supplemental passes up to the remaining count for each population and graph.
function current_selection()
    t = read_outcomes(joinpath(LIBRARY,"attempts.csv"))
    pool = initial_pool()
    chosen = falses(nrow(t))
    @assert allunique(t.seed) && isempty(intersect(t.seed,pool.seed))

    # Each new batch appends case indices. Earlier selected starts never change.
    for q in eachrow(quotas(pool,t))
        indices = findall((t.population.==q.population).&(t.graph.==q.graph).&t.accepted)
        @assert issorted(t.case_index[indices]) && allunique(t.case_index[indices])
        chosen[first(indices,min(length(indices),25-q.prior))] .= true
    end
    selected = t[chosen,:]
    @assert nrow(selected)==56-sum(quotas(pool,t).needed)
    hashes = String[]

    # Validate the seven tests before making any new price chart.
    for r in eachrow(selected)
        @assert verify_trial(r).failures==0
        values = CSV.read(r.output,DataFrame;ntasks=1,select=[:price]).price
        push!(hashes,bytes2hex(sha256(reinterpret(UInt8,values))))
    end
    selected.price_digest = hashes
    @assert allunique(hashes) && isempty(intersect(hashes,pool.price_digest))
    return selected
end

# Keep the last signed-off snapshot intact when writing additional review sheets.
function inspect_subset(args)
    t = current_selection()
    file = joinpath(LIBRARY,"visual-log.csv")
    fields = [:seed,:price_digest]
    log = isfile(file) ? CSV.read(file,DataFrame;ntasks=1,stringtype=String) : t[1:0,fields]
    @assert isequal(log,t[1:nrow(log),fields])
    ids = joinpath(LIBRARY,"pending.csv")

    # Record only an explicitly reviewed set of seeds and their corresponding prices.
    if !isempty(args)
        approved = CSV.read(ids,DataFrame;ntasks=1,stringtype=String)
        @assert parse.(Int,args)==approved.seed
        log = vcat(log,approved)
        @assert isequal(log,t[1:nrow(log),fields])
        save_table(file,log)
    end
    added = t[nrow(log)+1:end,:]
    save_table(ids,added[:,fields])
    review_pages(added)
    println("Inspected ",nrow(log)," of ",nrow(t)," selected supplements. Pending ",nrow(added),
        " on ",cld(nrow(added),5)," sheets.")
    println(join(added.seed," "))
end

# Invoke with no arguments to generate a snapshot or supply the ordered seeds after visual review.
if abspath(PROGRAM_FILE)==@__FILE__
    inspect_subset(ARGS)
end
