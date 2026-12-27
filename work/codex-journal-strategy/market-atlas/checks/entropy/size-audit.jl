# Check the full ledger against the price histories, independently of the scoring functions.
include("size-choose.jl")
const AUDIT_KEYS = (:excess_kurtosis,:signed1,:abs1,:abs10,:abs50,:signed_rmse,:abs_rmse)

# Rebuild each lag from within-session pairs with a common mean and variance.
function profile(x,lags=50)
    u = x.-mean(x)
    variance = sum(abs2,u)/length(u)
    @assert size(x)==(389,6) && variance>0
    return [sum(u[i,d]*u[i+j,d] for d in 1:6 for i in 1:389-j)/(6*(389-j)*variance)
        for j in 1:lags] # exclude j pairs per session at lag j
end

# Recompute the seven unrounded checks from differences in log prices and a direct moment ratio.
function verify_trial(row)
    t = CSV.read(row.output,DataFrame;ntasks=1)
    @assert t.minute==1:2340 && all(>(0),t.price) && all(isfinite,t.price)
    @assert all(t.trading.<=t.covered) && issorted(t.covered) && last(t.covered)==row.covered<=row.population
    @assert t.purchases.+t.sales==t.first_fills.+t.rapid.+t.later
    @assert t.purchases.-t.sales==t.first_net.+t.rapid_net.+t.later_net
    @assert all(0 .<= t.strong .<= 60) && all(>(0),t.posted)
    growth = 100 .* diff(log.(reshape(t.price,390,6));dims=1) # percent per minute
    s,a = profile(growth),profile(abs.(growth))
    v = growth.-mean(growth)
    kurt = mean(v.^4)/mean(v.^2)^2-3
    anchors = [kurt,s[1],a[1],a[10],a[50]]
    errors = [sqrt(sum(abs2,s.-REFERENCE.curves.signed)/50),sqrt(sum(abs2,a.-REFERENCE.curves.absolute)/50)]
    inside = REFERENCE.bounds[:,1].<=anchors.<=REFERENCE.bounds[:,3]
    tests = [inside;errors.<=REFERENCE.tolerance]
    @assert tests==[row[key]<=1 for key in RATIOS] && row.accepted==all(tests)
    @assert isapprox([row[key] for key in AUDIT_KEYS],[anchors;errors];atol=1e-9,rtol=1e-10)
    @assert isapprox(mean(a[10:50]),row.late;atol=1e-12) && isapprox(sqrt(mean(abs2,v)),row.sd)
    return (;mask=join(Int.(tests)),failures=count(!,tests),zero_steps=count(iszero,growth),
        direct=mean(t.sell_moves.+t.buy_moves),seats=mean(t.trading),volume=mean(t.purchases.+t.sales))
end

# Use only entire batches. The smoke tests and the archived histories belong to separate experiments.
function audit_frames(names)
    attempts = vcat([read_batch(name) for name in names]...)
    @assert allunique(attempts,UNIT) && allunique(attempts.output)
    checks = DataFrame([verify_trial(row) for row in eachrow(attempts)])
    return hcat(attempts,checks)
end

# Confirm whether high or low one-minute persistence is keeping otherwise plausible histories out.
function margins(t)
    rows = NamedTuple[]

    # Each limit is checked on its original scale, keeping the direction of misses visible.
    for g in groupby(t,VARIABLES)
        id = NamedTuple(first(eachrow(g))[VARIABLES])
        @assert allunique(g.seed)
        hits = count(g.accepted)
        alone = count(==(1),g.failures)
        below = count(<(REFERENCE.bounds[3,1]),g.abs1)
        above = count(>(REFERENCE.bounds[3,3]),g.abs1)
        lag1only = count(==("1101111"),g.mask)
        late = count(r->r.d_abs10>1 || r.d_abs50>1,eachrow(g))
        push!(rows,(;id...,attempts=nrow(g),hits,alone,below,above,lag1only,late))
    end
    return DataFrame(rows)
end

# Screen for consistency before the independent tests are assembled.
if abspath(PROGRAM_FILE)==@__FILE__
    files = [name for name in readdir(joinpath(TRIALS,"runs")) if startswith(name,"scan-")]
    @assert length(files)==18
    screen = audit_frames(files)
    @assert nrow(screen)==144
    save_table(joinpath(TRIALS,"screen-audited.csv"),screen)
    save_table(joinpath(TRIALS,"screen-misses.csv"),margins(screen))
    println("Recomputed ",nrow(screen)," histories and ",7nrow(screen)," decisions.")
end
