# Compare six sessions of log returns at one or five minutes without crossing a session boundary.
using Statistics, Serialization # reference distributions and reusable numeric targets
include("sample-design.jl")
include("../../../../../../studies/figures/paper/GrowthFacts.jl")
const ANCHORS = (:excess_kurtosis,:signed1,:abs1,:abs10,:abs50)
const CHECKS = (ANCHORS...,:signed_curve,:absolute_curve)
const RATIOS = [Symbol("d_",key) for key in CHECKS]
const TARGET_FILE = joinpath(FOLDER,"targets.jls")

# At five minutes the first autocorrelation refers to five minutes, and the last two to ten and fifty.
function observations(price,step)
    @assert step in (1,5) && length(price)==2340 && all(isfinite,price) && all(>(0),price)
    p = permutedims(reshape(price,390,6))[:,step:step:390] # take the closing minute of each bar
    g = log.(p[:,2:end]./p[:,1:end-1]) # six rows keep all pairs within sessions
    @assert length(g)==6*(390÷step-1)
    scale = std(g;corrected=false)
    excess = scale>0 ? mean(((g.-mean(g))./scale).^4)-3 : NaN
    a = abs.(g)
    signed = [withinacf(g,k) for k in 1:(50÷step)]
    absolute = [withinacf(a,k) for k in 1:(50÷step)]
    anchor = [excess,signed[1],absolute[1],absolute[10÷step],absolute[50÷step]]
    return (;anchor,signed,absolute)
end

# Make an invalid curve count as a miss even if all the individual anchors are finite.
curve_error(x,y) = sqrt(mean(abs2,x.-y))
distance(x) = isfinite(x) ? abs(x) : Inf

# Measure asymmetric deviations on the scale of the corresponding SPY interval.
function score(o,target;ref=target.curves)
    low,mid,high = eachcol(target.bounds)
    denom = ifelse.(o.anchor.<mid,mid.-low,high.-mid)
    errors = [curve_error(o.signed,ref.signed),curve_error(o.absolute,ref.absolute)]
    ratios = distance.([(o.anchor.-mid)./denom;errors./target.tolerance])
    D,idx = findmax(ratios)
    return (;NamedTuple{ANCHORS}(o.anchor)...,signed_rmse=errors[1],abs_rmse=errors[2],
        NamedTuple{Tuple(RATIOS)}(ratios)...,D,limiting=string(CHECKS[idx]),
        anchors_pass=maximum(ratios[1:5])<=1,accepted=D<=1,weight=exp(-D^2/2))
end

# Load one distinct history per setting and random start, even if both comparison groups use it.
function score_runs(jobs,step,target)
    rows = NamedTuple[]
    @assert allunique(jobs)

    # Validate the provenance and ordering of every stored close.
    for (k,seed) in jobs
        c = PRIOR_GRID[k]
        file = record_file(k,seed)
        t = CSV.read(file,DataFrame;ntasks=1)
        @assert t.minute==1:2340 && all(==(seed),t.seed) && all(key->all(==(c[key]),t[!,key]),keys(c))
        result = score(observations(t.price,step),target)
        push!(rows,(;c...,seed,step,result...,file))
    end
    return DataFrame(rows)
end

# Include failed settings in both the denominator and the soft ranking.
function by_setting(t)
    return combine(groupby(t,[:config,:graph,:social,:reset,:width]),nrow=>:runs,
        :anchors_pass=>sum=>:anchors_pass,:accepted=>sum=>:accepted,:weight=>mean=>:mean_weight,
        :D=>median=>:median_D,:D=>minimum=>:best_D)
end
