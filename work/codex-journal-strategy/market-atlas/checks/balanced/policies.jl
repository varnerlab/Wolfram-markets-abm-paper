# Reconstruct the frozen assignment of policies for each member of the final collection.
include("assemble.jl")
module Exact
include("source/ensemble.jl")
end


# A code from 0 through 242 encodes the five signals in one private state.
const ROW_A2 = [sum((k-3)*DIGITS[i,k] for k in 1:5) for i in 1:243] # twice the alignment
const ROW_MOVES = [sum(abs,DIGITS[i,:]) for i in 1:243]
const ROW_SIGN = [sum(DIGITS[i,:]) for i in 1:243]

# Recover the fifth master draw in the same order as the market constructor.
function entry_key(seed)
    master = Xoshiro(seed)

    # The four streams for attention, news, price sensitivity and ordering precede entry.
    for _ in 1:4
        rand(master,UInt64)
    end
    return rand(master,UInt64)
end

# Record the policy distribution and its exact normalization for each original social preference.
function distribution(j)
    inputs = Engine.construct_inputs((;social=j,width=0.375))
    mix = Engine.buildentrymix(inputs.settings)
    @assert mix.pricesensitive==0 && inputs.settings.lean==inputs.settings.hold==0
    @assert mix.chances[1,:,:]==mix.chances[2,:,:]==mix.chances[3,:,:]
    p = mix.chances[1,:,:]
    return (;lower=p[:,1],upper=p[:,1]+p[:,2],theory=Exact.ensemble(j))
end
const LAWS = Dict(j=>distribution(j) for j in (0.0,-0.75))

# Use the exact sequence of scalar uniform draws for the three private states and five signals.
@inline function draw_row(rng,law)
    code = 0
    step = 1

    # A ternary digit encodes a downward move, holding or an upward move, respectively.
    @inbounds for k in 1:5
        u = rand(rng)
        code += step*Int((u>=law.lower[k])+(u>=law.upper[k]))
        step *= 3
    end
    return code
end

# Measure empirical Shannon entropy of the complete policies in this finite sample of founders.
function frequency_summary!(codes)
    sort!(codes)
    n = length(codes)
    total = 0.0
    unique_count = 0
    start = 1

    # Group adjacent equal policy numbers and accumulate the frequency term once.
    for i in 2:n+1
        i<=n && codes[i]==codes[start] && continue
        count = i-start
        total += count*log(count)
        unique_count += 1
        start = i
    end
    return (;sample_H=log(n)-total/n,unique_count)
end

# Validate selected starts directly against every original founder in both exchanges.
function recover(c;validate=false)
    n,k,j = c.population,c.limit,c.social
    law = LAWS[j]
    model = law.theory
    rng = Xoshiro(0)
    subset = Xoshiro(17_000_000+c.seed) # original fixed-seat lottery
    check_rng = copy(subset)
    full = validate ? Engine.initial_state(Engine.construct_inputs(c),merge(c,(;side=isqrt(n÷2))),c.seed) : nothing
    codes = Vector{Int32}(undef,n)
    na = total2 = active2 = moving = net = 0
    reduced = zeros(Int,27)

    # Each venue has its own entry stream. The seat lottery continues across venues.
    for home in 1:2
        stream = entry_key(c.seed+20_000*(home-1))
        access = randperm(subset,n÷2).<=k÷2

        # Compare the original engine and the independent reconstruction before proceeding.
        if validate
            market = full.pilot.markets[home]
            @assert market.entryseed==stream && all(iszero,market.born)
            @assert work_area(market,k,check_rng).access==access
        end

        # Time zero sets the low 32 bits of the seat-specific stream key to zero.
        @inbounds for i in 1:n÷2
            key = (UInt128(stream)<<64)+(UInt128(i)<<32)
            Random.seed!(rng,key)
            rand(rng) # price-sensitivity draw precedes the policy, even at probability zero
            a,b,d = draw_row(rng,law),draw_row(rng,law),draw_row(rng,law)

            # Validate all fifteen decisions for this founder, including nonlisteners.
            if validate
                @assert (a,b,d)==(market.rules[i,1],market.rules[i,2],market.rules[i,3])
            end
            codes[i+(home-1)*(n÷2)] = a+243*(b+243d) # unique integer for a whole policy
            alignment2 = ROW_A2[a+1]+ROW_A2[b+1]+ROW_A2[d+1]
            total2 += alignment2

            # Only assigned listeners can query a nonzero signal. Others have three accessible cells.
            if access[i]
                na += 1
                active2 += alignment2
                moving += ROW_MOVES[a+1]+ROW_MOVES[b+1]+ROW_MOVES[d+1]
                net += ROW_SIGN[a+1]+ROW_SIGN[b+1]+ROW_SIGN[d+1]
            else
                id = 14+DIGITS[a+1,3]+3DIGITS[b+1,3]+9DIGITS[d+1,3] # zero-signal profile
                reduced[id] += 1
            end
        end
    end
    @assert na==k && sum(reduced)==n-k
    summary = frequency_summary!(codes)
    mean_A = total2/(2n)
    listener_A = active2/(2k)
    mean_E = -j*mean_A
    listener_E = -j*listener_A
    z = (listener_A-model.A)*sqrt(k/model.variance) # deviation in standard errors under the draw law
    z_E = iszero(j) ? missing : -sign(j)*z
    restricted = 3log(3)+(model.S-3log(3))*(k/n)
    return (;theory_H=model.S,theory_A=model.A,theory_E=model.E,mean_A,mean_E,
        total_energy=n*mean_E,log_probability=-n*(mean_E+model.logZ),listener_A,listener_E,z,z_E,
        listener_moves=moving/k,listener_net=net/k,restricted_H=restricted,
        zero_profiles=count(>(0),reduced),summary...)
end

# Collect the measured and theoretical initial-policy statistics in the same order as the market index.
function policy_index(t)
    previous = read_outcomes("checks/boltzmann/qualified.csv")
    original = Dict(r.seed=>NamedTuple(r) for r in eachrow(previous))
    rows = Vector{NamedTuple}(undef,nrow(t))

    # Rebuild every policy and compare previously measured statistics with the separate seed archive.
    Threads.@threads :greedy for i in 1:nrow(t)
        c = NamedTuple(t[i,:])
        item = recover(c)

        # Only the supplemental starts lack an earlier policy record.
        if c.collection!="Supplement"
            old = original[c.seed]
            @assert all(k->isequal(old[k],item[k]),keys(item))
        end
        rows[i] = item
    end
    scores = DataFrame(rows)
    @assert all(scores.zero_profiles.==27) && all(scores.unique_count.<=t.population)
    @assert all(scores.total_energy.==scores.mean_E.*t.population)
    @assert all(scores.mean_E.==(-t.social).*scores.mean_A)
    return hcat(t,scores)
end

# Audit that the predetermined supplemental schedule, past selections and remaining slots agree.
function audit_schedule(t)
    prior = initial_pool()
    actual = read_outcomes(joinpath(LIBRARY,"attempts.csv"))
    @assert nrow(actual)%8==0 && allunique(actual.seed)
    @assert all(iszero,quotas(prior,actual).needed)
    @assert Set(prior.seed)==Set(t.seed[t.collection.!="Supplement"])
    empty_ledger = DataFrame(population=Int[],config=Int[],accepted=Bool[],seed=Int[])

    # Reconstruct each adaptive batch strictly from earlier outcomes, without future pass information.
    for (b,ids) in enumerate(Iterators.partition(1:nrow(actual),8))
        preceding = b==1 ? empty_ledger : actual[1:first(ids)-1,:]
        q = quotas(prior,preceding)
        plan = allocate(filter(:needed=> >(0),q),b)
        @assert isequal(plan,actual[ids,names(plan)])
    end
    keep = Set(t.seed)
    @assert allunique(t.price_digest) && allunique(t.seed)

    # Check each set of 25 against the first qualifying starts in the frozen plan.
    for r in eachrow(quotas(prior,actual))
        g = filter(a->a.population==r.population && a.graph==r.graph && a.accepted,actual)
        @assert issorted(g.case_index) && allunique(g.case_index)
        @assert [s in keep for s in g.seed]==[i<=25-r.prior for i in 1:nrow(g)]
    end
    return actual
end

# Combine every attempt without merging the three sampling designs into a single yield estimate.
function write_ledger(t,actual)
    prior = DataFrame[]

    # Keep the archived attempt order and collection label.
    for source in ("Baseline-Markets","Market-Library","Supplement")
        rows = source=="Supplement" ? select(actual,PUBLIC_COLUMNS) : read_outcomes(joinpath(source,"attempts.csv"))
        rows.collection .= source
        push!(prior,rows)
    end
    full = vcat(prior...;cols=:setequal)
    ids = Set(t.seed)
    full.selected = [s in ids for s in full.seed]
    @assert nrow(full)==2912+nrow(actual) && allunique(full.seed)
    @assert count(full.selected)==400 && all(full.accepted[full.selected])
    @assert all(full.accepted.==(full.mask.=="1111111")) && all(full.accepted.==iszero.(full.failures))
    save_table(joinpath(COLLECTION,"attempts.csv"),full)
    summary = NamedTuple[]

    # Keep each miss visible even when another statistic fails on the same history.
    for g in groupby(full,[:collection,:population,:graph];sort=true)
        misses = NamedTuple{Tuple(Symbol.("miss_".*String.(TEST_NAMES)))}(
            Tuple(count(s->s[i]=='0',g.mask) for i in 1:7))
        @assert sum(values(misses))==sum(g.failures)
        row = (;collection=g.collection[1],population=g.population[1],graph=g.graph[1],social=g.social[1],
            attempts=nrow(g),qualified=count(g.accepted),selected=count(g.selected),misses...)
        push!(summary,row)
    end
    save_table(joinpath(COLLECTION,"screening.csv"),DataFrame(summary))
    return full
end

# Require explicit comparison with the inspected price records before adding a chart to the portable reader.
function complete_index()
    t = read_outcomes(joinpath(COLLECTION,"markets.csv"))
    actual = audit_schedule(t)
    reviewed = CSV.read(joinpath(LIBRARY,"visual-log.csv"),DataFrame;ntasks=1,stringtype=String)
    selected = filter(:collection=> ==("Supplement"),t)
    fields = [:seed,:price_digest]
    @assert nrow(reviewed)==56 && isequal(sort(reviewed,:seed),sort(selected[:,fields],:seed))
    @assert isequal(reviewed,CSV.read(joinpath(LIBRARY,"inspect.csv"),DataFrame;ntasks=1,stringtype=String))
    ok = t[:,fields]
    ok.visible .= true
    save_table(joinpath(COLLECTION,"reviewed.csv"),ok)
    full = write_ledger(t,actual)
    data = policy_index(select(t,[PUBLIC_COLUMNS;:path;:price_digest;:collection;:number]))
    save_table(joinpath(COLLECTION,"markets.csv"),data)

    # Each subset keeps the global seed and the display number within its population.
    for g in groupby(data,:population)
        @assert g.number==1:100
        save_table(joinpath(COLLECTION,"markets-$(first(g.population)).csv"),g)
    end
    save_table(joinpath(COLLECTION,"spy-bounds.csv"),
        DataFrame(metric=collect(string.(ANCHORS)),p10=REFERENCE.bounds[:,1],median=REFERENCE.bounds[:,2],p90=REFERENCE.bounds[:,3]))
    save_table(joinpath(COLLECTION,"spy-curves.csv"),
        DataFrame(lag_minutes=1:50,signed=REFERENCE.curves.signed,absolute=REFERENCE.curves.absolute))
    save_table(joinpath(COLLECTION,"spy-curve-limits.csv"),
        DataFrame(statistic=["signed_rmse","abs_rmse"],maximum_rmse=REFERENCE.tolerance))
    println("Verified the schedule and ",nrow(full)," unique attempts. Reconstructed ",sum(data.population)," founder policies.")
    println("Supplemental starts ",nrow(actual),", of which ",count(actual.accepted)," passed and 56 entered the collection.")
    println("Median growth standard deviation in percent per minute ",median(data.sd),". Empty minutes ",sum(data.empty_minutes))
end

# Run after both assembly and the final six-session review.
if abspath(PROGRAM_FILE)==@__FILE__
    complete_index()
end
