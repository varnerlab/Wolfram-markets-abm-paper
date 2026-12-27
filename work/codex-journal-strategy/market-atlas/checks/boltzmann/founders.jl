# Read the original engine to validate recovered policy assignments without trading.
include("../../size-audit.jl")
module Exact
include("source/ensemble.jl")
end
const DEST = "checks/boltzmann"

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

# Keep the fixed-size study separate from the earlier exploration, with one row per unique start.
function main()
    readtable(file) = CSV.read(file,DataFrame;ntasks=1,stringtype=String,types=Dict(:mask=>String))
    base = readtable("Baseline-Markets/attempts.csv")
    earlier = readtable("Market-Library/attempts.csv")
    @assert nrow(base)==2048 && nrow(earlier)==864 && count(base.accepted)==253 && count(earlier.accepted)==109
    base.sample .= "baseline"
    earlier.sample .= "earlier"
    t = vcat(base,earlier)
    @assert allunique(t.seed) && all(t.accepted.==(t.mask.=="1111111"))
    @assert Set(t.seed[t.accepted])==Set(readtable("qualifying-markets.csv").seed)

    # First reproduce an archived statistic and check one full population at each size.
    r = first(eachrow(readtable("qualifying-markets.csv")))
    prices = CSV.read(r.path,DataFrame;ntasks=1).price
    @assert score(observations(prices,1),REFERENCE).excess_kurtosis==r.excess_kurtosis
    println("Verified seed ",r.seed," excess kurtosis ",r.excess_kurtosis)
    starts = NamedTuple.(eachrow(t))

    # Use all four graph types for validation.
    for (n,graph) in zip((8192,32768,131072,524288),("preferential","smallworld","grid","random"))
        c = first(filter(x->x.population==n && x.graph==graph,starts))
        @assert isequal(recover(c;validate=true),recover(c))
        println("Validated all founder policies and listener assignments at ",n," ",graph)
        flush(stdout)
    end
    out = Vector{NamedTuple}(undef,nrow(t))

    # Reconstruct only the initial assignments. No price, trading, news or replacement simulation runs.
    for batch in Iterators.partition(1:nrow(t),256)

        # Give each job its own random streams and policy counters.
        Threads.@threads :greedy for i in batch
            out[i] = recover(starts[i])
        end
        println("Recovered ",last(batch)," of ",nrow(t))
        flush(stdout)
    end
    results = hcat(t,DataFrame(out))
    @assert all(results.zero_profiles.==27)
    CSV.write(joinpath(DEST,"all.csv"),results)
    CSV.write(joinpath(DEST,"qualified.csv"),filter(:accepted=>identity,results))
    println("Reconstructed ",sum(t.population)," founders across ",nrow(t)," markets.")
end
main()
