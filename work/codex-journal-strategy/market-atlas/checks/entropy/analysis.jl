# Summarize every generated market. All estimates use starts as independent units.
include("ensemble.jl")
using Random
const RESAMPLES = 20000
const TESTS = [:excess_kurtosis,:signed1,:abs1,:abs10,:abs50,:signed_curve,:absolute_curve]
const ARMS = ["contrarian","neutral","following"]

# Summarize decision counts before averaging across starts. Exclude zero signals and direct news moves.
function summarize_queries(c)
    path = replace(c.output,".csv.gz"=>"-decisions.csv")
    d = CSV.read(path,DataFrame;ntasks=1)
    @assert nrow(d)==240 && allunique(d,[:h,:bin,:move,:visit,:period])
    laws = cell.(c.effective_J,d.h,d.bin)
    x = d.bin./2
    fresh = d.visit.==1
    measured = d.period.==2
    firstuse = fresh .& measured
    repeatuse = .!fresh .& measured
    @assert sum(d.n[firstuse])>0 && sum(d.n[repeatuse])>0
    direction = sign.(x).*d.move
    expected = sign.(x).*getproperty.(laws,:step)
    score = x.*(d.move.-getproperty.(laws,:step))
    info = x.^2 .*getproperty.(laws,:variance)
    ent = getproperty.(laws,:entropy)
    total(m) = sum(d.n[m])
    weighted(y,m) = sum(d.n[m].*y[m])
    average(y,m) = weighted(y,m)/total(m)
    hits = total(measured)
    revealed = total(firstuse)
    M = 6*390 # minutes in six recorded sessions
    @assert hits<=c.limit*M*60

    # The score includes warm-up. Each previously unqueried cell supplies one independent innovation.
    full_score = weighted(score,fresh)
    full_info = weighted(info,fresh)
    moderate = abs.(d.bin).==1
    return (;queries=hits,first_uses=revealed,repeat_share=1-revealed/hits,
        first_observed=average(direction,firstuse),first_expected=average(expected,firstuse),
        first_error=average(direction.-expected,firstuse),repeat_observed=average(direction,repeatuse),
        repeat_expected=average(expected,repeatuse),repeat_error=average(direction.-expected,repeatuse),
        queries_min=hits/M,fresh_min=revealed/M,exposed_nats_min=weighted(ent,firstuse)/M,
        moderate_share=total(moderate .& measured)/hits,moderate_first=total(moderate .& firstuse)/revealed,
        moderate_info=weighted(info,moderate .& fresh)/full_info,
        full_score,full_info,normalized_score=full_score/sqrt(full_info))
end

# Read independent summaries while preserving complete paired starts and every failed market.
function prepare(t;arms=ARMS)
    live = sort(filter(r->r.limit>0,t),[:case_index,:effective_J])
    @assert length(unique(live.seed))*length(arms)==nrow(live)
    @assert all(g->g.arm==arms && length(unique(g.graph))==1,groupby(live,:seed))
    rows = NamedTuple[]

    # Measure the absolute difference of minute buy and sell fills, in shares, independently of volume.
    for c in eachrow(live)
        a = CSV.read(c.output,DataFrame;ntasks=1)
        @assert a.minute==1:2340 && all(a.purchases.+a.sales.==a.first_fills.+a.rapid.+a.later)
        @assert count(k->c[Symbol("d_",k)]>1,TESTS)==c.failures
        @assert c.accepted==(c.failures==0)
        imbalance = mean(abs.(a.purchases.-a.sales))
        fresh_imbalance = mean(abs.(a.first_net))
        push!(rows,(;summarize_queries(c)...,imbalance,fresh_imbalance,exits=mean(a.entries),
            first_fills=mean(a.first_fills)))
    end
    return hcat(live,DataFrame(rows))
end

# Each resampled start contributes all three histories. Keep the count from each network fixed.
function indices(controls)
    rng = Xoshiro(818_419)
    strata = [findall(==(g),controls.graph) for g in unique(controls.graph)]
    @assert length(strata)==4 && all(length.(strata).==nrow(controls)÷4)
    return reduce(vcat,[rand(rng,s,length(s),RESAMPLES) for s in strata])
end

# Keep the orientation of every difference explicit. Percentile intervals are pointwise.
function summarize(t)
    arms = [filter(:arm=>==(a),t) for a in ARMS]
    a,z,b = arms
    @assert a.seed==b.seed==z.seed
    ix = indices(a)
    effects = NamedTuple[]
    networks = NamedTuple[]
    metrics = [:abs10,:abs1,:abs50,:late,:signed1,:excess_kurtosis,:signed_rmse,:abs_rmse,
        :sd,:volume,:imbalance,:fresh_imbalance,:exits,:first_fills,:accepted,:queries_min,:fresh_min,
        :repeat_share,:exposed_nats_min,:moderate_share,:moderate_first,:moderate_info,
        :first_observed,:first_expected,:first_error,:repeat_observed,:repeat_expected,:repeat_error,
        :normalized_score]

    # The primary contrast is the mean paired difference in the lag-ten autocorrelation of absolute growth.
    for key in metrics
        av,zv,bv = [Float64.(u[!,key]) for u in arms]
        delta = bv.-av
        lo,hi = quantile(vec(mean(delta[ix];dims=1)),[0.025,0.975])
        push!(effects,(;key,n=length(delta),contrarian=mean(av),neutral=mean(zv),following=mean(bv),
            diff=mean(delta),lo,hi,positive=count(>(0),delta),negative=count(<(0),delta),median=median(delta)))

        # Save the paired differences by graph for checks of heterogeneity.
        for graph in unique(a.graph)
            k = findall(==(graph),a.graph)
            push!(networks,(;key,graph,n=length(k),contrarian=mean(av[k]),neutral=mean(zv[k]),
                following=mean(bv[k]),diff=mean(delta[k]),positive=count(>(0),delta[k])))
        end
    end
    return DataFrame(effects),DataFrame(networks)
end

# Report each miss, even when several checks fail together.
function check_counts(t)
    rows = NamedTuple[]

    # Count disabled-access controls separately, since paired outcomes duplicate one another.
    for g in groupby(t,[:limit,:arm];sort=true)
        failures = NamedTuple{Tuple(TESTS)}(Tuple(count(>(1),g[!,Symbol("d_",k)]) for k in TESTS))
        push!(rows,(;listeners=first(g.limit),arm=first(g.arm),n=nrow(g),passes=count(g.accepted),
            failed=nrow(g)-count(g.accepted),failures...))
    end
    return DataFrame(rows)
end

# Use the complete design for all published files. A preview writes only to standard output.
function analyze(preview)
    t = CSV.read(joinpath(OUT,"attempts.csv"),DataFrame;ntasks=1,stringtype=String)
    plan = CSV.read(joinpath(OUT,"plan.csv"),DataFrame;ntasks=1,stringtype=String)
    @assert isequal(t[:,names(plan)],plan[1:nrow(t),:])
    live = prepare(t)
    effects,networks = summarize(live)
    failures = check_counts(t)
    show(stdout,MIME"text/plain"(),effects;allrows=true,allcols=true)
    println()
    show(stdout,MIME"text/plain"(),failures;allcols=true)
    println()

    # Prevent interim results from being mistaken for final figures.
    if !preview
        @assert nrow(live)==96 && nrow(t)==nrow(plan)==104
        CSV.write(joinpath(OUT,"measured.csv"),live)
        CSV.write(joinpath(OUT,"effects.csv"),effects)
        CSV.write(joinpath(OUT,"graphs.csv"),networks)
        CSV.write(joinpath(OUT,"failures.csv"),failures)
    end
end

# A preview reads only completed four-start blocks.
if abspath(PROGRAM_FILE)==@__FILE__
    analyze("--preview" in ARGS)
end
