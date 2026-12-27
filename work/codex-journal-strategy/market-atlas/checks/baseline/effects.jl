# Summarize the balanced 64-start pilot, including every failure.
include("pilot-engine.jl")
using SHA # verify the identities of paired histories after loading

# Reconstruct the planned change within each start before comparing different starts.
function contrasts(v)
    baseline,choice,wide,both = v
    low = baseline-choice
    high = wide-both
    reversal = wide-baseline
    mixed = both-choice
    @assert isapprox(high-low,reversal-mixed;atol=1e-10)
    return (;policy_narrow=low,policy_wide=high,policy=(low+high)/2,
        width_reverse=reversal,width_choice=mixed,width=(reversal+mixed)/2,interaction=high-low)
end

# Preserve the entire paired unit and check its order against the original assignment.
function paired_differences(t)
    metrics = [:abs10,:excess_kurtosis,:signed1,:abs1,:abs50,:late,:signed_rmse,:abs_rmse,:accepted]
    rows = NamedTuple[]

    # Subtract measurements from the same start, with the four branches in their planned order.
    for g in groupby(t,:seed)
        @assert g.arm==first.(collect(CONDITIONS)) && length(unique(g.graph))==1
        seed,graph = first(g.seed),first(g.graph)

        # Record the seven contrasts for each measurement, including the joint pass indicator.
        for metric in metrics
            diff = contrasts(Float64.(g[!,metric]))
            push!(rows,(;seed,graph,metric=string(metric),diff...))
        end
    end
    return DataFrame(rows)
end

# Choose the nearest larger complete batch for a two-sided normal-approximation interval.
function planned_starts(sd,half)
    return max(16,16ceil(Int,(1.96sd/half)^2/16)) # 16 starts, four per graph and policy combination
end

# Keep the four settings at equal weight in every bootstrap sample.
function summarize_pairs(pairs)
    rng = Xoshiro(20261226)
    samples = [16fld(j-1,16)+rand(rng,1:16) for j in 1:64, trial in 1:20000] # preserve 16 draws per setting
    rows = NamedTuple[]

    # The random draws for all measurements refer to the same ordered set of whole starts.
    for g in groupby(sort(pairs,[:graph,:seed]),:metric)
        @assert nrow(g)==64 && allunique(g.seed) && all(x->nrow(x)==16,groupby(g,:graph))
        metric = first(g.metric)
        target = metric=="abs10" ? 0.010 : metric=="excess_kurtosis" ? 1.0 : missing

        # Record mean contrasts, empirical intervals, direction counts and design precision.
        for contrast in names(g)[4:end]
            x = g[!,contrast]
            within = sqrt(mean(var(b[!,contrast]) for b in groupby(g,:graph)))
            draws = vec(mean(x[samples];dims=1))
            lo,hi = quantile(draws,[0.025,0.975])
            required = ismissing(target) ? missing : planned_starts(within,target)
            padded = ismissing(target) ? missing : planned_starts(1.25within,target)
            push!(rows,(;metric,contrast,starts=length(x),estimate=mean(x),lo,hi,median=median(x),
                positive=count(>(0),x),negative=count(<(0),x),within,target,required,padded))
        end
    end
    return DataFrame(rows)
end

# Recheck each raw history independently of the batch scoring function.
function check_pilot()
    t = CSV.read(joinpath(PILOT_DIR,"histories.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
    design = CSV.read(joinpath(PILOT_DIR,"design.csv"),DataFrame;ntasks=1)
    @assert nrow(t)==256 && isequal(t[:,names(design)],design)
    @assert allunique(t.output) && allunique(t,[:seed,:arm]) && length(unique(t.seed))==64
    digests = String[]

    # Recompute the checks, including the public news sequence across each group of four.
    for g in groupby(t,:seed)
        news = CSV.read(first(g.output),DataFrame;ntasks=1,select=[:strong]).strong

        # Compare 1,792 recorded decisions against the full-precision minute closes.
        for r in eachrow(g)
            path = CSV.read(r.output,DataFrame;ntasks=1)
            @assert size(path)==(2340,26) && path.strong==news
            push!(digests,bytes2hex(sha256(reinterpret(UInt8,path.price))))
            check = verify_trial(r)
            @assert all(k->check[k]==r[k],keys(check)) && r.accepted==iszero(check.failures)
        end
    end
    @assert allunique(digests)
    paired = paired_differences(t)
    summary = summarize_pairs(paired)
    save_table(joinpath(PILOT_DIR,"contrasts.csv"),paired)
    save_table(joinpath(PILOT_DIR,"effects.csv"),summary)
    arms = combine(groupby(t,[:arm,:reset,:width]),nrow=>:starts,:accepted=>sum=>:passes,
        :abs10=>mean=>:abs10,:excess_kurtosis=>mean=>:excess_kurtosis,:signed1=>mean=>:signed1)
    save_table(joinpath(PILOT_DIR,"arms.csv"),arms)
    println("Verified 64 complete matched starts, 256 paths and 1792 decisions.")
end

# Rebuild the numerical report without rerunning any simulation.
if abspath(PROGRAM_FILE)==@__FILE__
    check_pilot()
end
