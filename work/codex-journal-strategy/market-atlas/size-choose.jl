# Allocate simulation effort using joint passes, keeping tuning separate from confirmation.
include("size-grid.jl")
const FIT_SIZES = (8192,32768,131072)
const VARIABLES = [:population,:limit,:inventory,:width]
const UNIT = [:group,:population,:limit,:inventory,:width,:seed]
const FOCUS = 0.25 # proposed joint pass probability

# The upper tail of Beta(1+s,1+n-s) equals a binomial cumulative probability.
function posterior_at_least(s,n,goal=FOCUS)
    @assert 0<=s<=n && 0<goal<1
    value = sum(binomial(big(n+1),j)*BigFloat(goal)^j*(1-BigFloat(goal))^(n+1-j) for j in 0:s)
    return Float64(value)
end

# Use a Wilson interval for an observed proportion, with one trial per full market.
function interval(s,n)
    p = s/n
    z = 1.959963984540054
    center = (p+z^2/(2n))/(1+z^2/n)
    margin = z*sqrt(p*(1-p)/n+z^2/(4n^2))/(1+z^2/n)
    return (;rate=p,lower=max(0.0,center-margin),upper=min(1.0,center+margin))
end

# For each count retain all starts, including those failing several simultaneous checks.
function ranking(t)
    @assert allunique(t,UNIT)
    rows = NamedTuple[]

    # The four graph and policy combinations must occur equally often.
    for g in groupby(t,VARIABLES)
        n = nrow(g)
        @assert all(c->count(==(c.config),g.config)*4==n,BASE) && allunique(g.seed)
        s = count(g.accepted)
        headers = NamedTuple(first(eachrow(g))[VARIABLES])
        tests = NamedTuple{CHECKS}(Tuple(count(<=(1),g[!,key]) for key in RATIOS))
        prob = posterior_at_least(s,n)
        push!(rows,(;headers...,attempts=n,passes=s,interval(s,n)...,prob,median_D=median(g.D),
            tests...,avg_cluster=mean(g.late),median_abs1=median(g.abs1),median_sd=median(g.sd)))
    end
    return sort(DataFrame(rows),[:population,order(:prob,rev=true),:median_D,:limit])
end

# Require a complete plan and exact schedule for every published batch.
function read_batch(name)
    folder = joinpath(TRIALS,"runs",name)
    t = CSV.read(joinpath(folder,"attempts.csv"),DataFrame;ntasks=1)
    plan = CSV.read(joinpath(folder,"plan.csv"),DataFrame;ntasks=1)
    @assert isequal(t[:,names(plan)],plan) && allunique(t,UNIT)
    @assert all(r->r.accepted==all(k->r[k]<=1,RATIOS),eachrow(t))
    return t
end

# Collect the six completed powers of two before applying the next-stage rule.
function first_stage(n)
    grid = vcat([read_batch("scan-$n-$k") for k in (n÷32,n÷16,n÷8,n÷4,n÷2,n)]...)
    @assert nrow(grid)==48 && all(==("screen"),grid.group)
    return grid
end

# Select two observed candidates and one new neighboring value between them.
function listeners(n)
    ranks = ranking(first_stage(n))
    save_table(joinpath(TRIALS,"screen-$n.csv"),ranks)
    a,b = ranks.limit[1:2]
    midpoint(x,y) = 2round(Int,sqrt(x*y)/2) # require an even count split across the exchanges
    next = midpoint(a,b)

    # A midpoint already observed cannot expand the grid.
    if next in ranks.limit
        adjacent = first(filter(x->x==2a || 2x==a,ranks.limit))
        next = midpoint(a,adjacent)
    end
    @assert !(next in ranks.limit) && 0<next<n
    return (a,b,next)
end

# Use the same 16 tuning starts for each candidate. Only historical replications get the first eight too.
function tune_size(n)
    selected = listeners(n)
    @printf("Tuning N=%d at %s\n",n,string(selected))
    flush(stdout)

    # Each folder uses a single count and a predetermined 16-start block.
    for k in selected
        run_grid("tune-$n-$k",cases_for(:tune,n,k;count=16))
    end
    finish_size(n)
end

# Save the pooled tuning ranks as well as the 16-start comparison on identical inputs.
function finish_size(n)
    selected = listeners(n)
    second = vcat([read_batch("tune-$n-$k") for k in selected]...)
    @assert nrow(second)==48 && all(==("tune"),second.group)
    total = vcat(first_stage(n),second)
    both = filter(:limit=>in(selected),total)
    ranks = ranking(both)
    save_table(joinpath(TRIALS,"matched-$n.csv"),ranking(second))
    save_table(joinpath(TRIALS,"rank-$n.csv"),ranks)
    println("Selection at ",n," took ",first(ranks.limit)," seats with ",first(ranks.passes),"/",first(ranks.attempts))
    return total,ranks
end

# Process explicitly requested sizes only, leaving the fourth size untouched until a forecast exists.
if abspath(PROGRAM_FILE)==@__FILE__
    @assert isapprox(posterior_at_least(0,0),0.75)
    @assert isapprox(posterior_at_least(0,8),0.75^9) && isapprox(posterior_at_least(8,8),1-0.25^9)

    # The training sample contains only three market sizes.
    for x in ARGS
        n = parse(Int,x)
        @assert n in FIT_SIZES
        tune_size(n)
    end
end
