# Compare founder composition within each fixed setting and use intact matched triples for the intervention.
using CSV, DataFrames, Statistics, Random, Printf
const DEST = "checks/boltzmann"
const B = 20000
readtable(file) = CSV.read(file,DataFrame;ntasks=1,stringtype=String,types=Dict(:mask=>String))

# Compare successful starts with failures at the same size and on the same graph.
function contrast(t,key,rng)
    strata = groupby(t,[:population,:graph];sort=true)
    estimates = NamedTuple[]
    nulls = zeros(B)
    allx = Float64[]
    ally = Float64[]
    used = 0

    # Different sample sizes and listening counts lead to different natural units of variation.
    for g in strata
        all(ismissing,g[!,key]) && continue
        used += 1
        x = Float64.(g[!,key])
        @assert all(isfinite,x) && std(x)>0
        key in (:z,:z_E) || (x = (x.-mean(x))./std(x))
        flagged = g.accepted
        np = count(flagged)
        nf = length(x)-np
        @assert np>0 && nf>0
        gap = mean(x[flagged])-mean(x[.!flagged])
        push!(estimates,(;population=g.population[1],graph=g.graph[1],key,np,nf,gap))
        sx = sum(x)
        shuffled = copy(x)
        append!(allx,x.-mean(x))
        append!(ally,g.abs10.-mean(g.abs10))

        # Randomly relabel complete histories while keeping each cell's pass count unchanged.
        for b in eachindex(nulls)
            shuffle!(rng,shuffled)
            part = sum(@view shuffled[1:np])
            nulls[b] += part/np-(sx-part)/nf
        end
    end
    tab = DataFrame(estimates)
    observed = mean(tab.gap)
    nulls ./= used
    p = (1+count(v->abs(v)>=abs(observed),nulls))/(1+B)
    lo,hi = quantile(nulls,[0.025,0.975])
    return (;key,cells=used,passes=sum(tab.np),misses=sum(tab.nf),observed,lo,hi,p,
        correlation_abs10=cor(allx,ally)),tab
end

# Keep the two collections separate throughout. Network type and assigned preference are linked in both.
function selection()
    rng = Xoshiro(210259)
    t = readtable(joinpath(DEST,"all.csv"))
    totals = NamedTuple[]
    details = DataFrame[]

    # The energy of a neutral founder is identically zero and has no role in the primary comparison.
    for cohort in ("baseline","earlier")
        sub = filter(:sample=>==(cohort),t)
        @assert all(ismissing.(sub.z_E).==(sub.social.==0))
        @assert all(sub.total_energy.==sub.population.*sub.mean_E)
        @assert all(sub.mean_E.==(-sub.social).*sub.mean_A)

        # Compare the realized listener energy, listener alignment and empirical diversity of full policies.
        for k in (:z_E,:z,:sample_H,:unique_count,:listener_moves,:listener_net)
            result,cells = contrast(sub,k,rng)
            push!(totals,(;cohort,result...))
            cells.cohort .= cohort
            push!(details,cells)
        end
    end
    CSV.write(joinpath(DEST,"selection.csv"),DataFrame(totals))
    CSV.write(joinpath(DEST,"cells.csv"),vcat(details...))
    groups = groupby(t,[:sample,:population,:graph,:social,:accepted];sort=true)
    tab = combine(groups,nrow=>:histories,[:mean_E,:listener_E,:listener_A,:sample_H,:unique_count,:abs10,
        :signed1,:abs1,:abs50,:excess_kurtosis,:volume].=>mean)
    CSV.write(joinpath(DEST,"settings.csv"),tab)
end

# Reconstruct paired differences without pooling different networks, altered policies or disabled listeners.
function paired()
    t = readtable("checks/entropy/measured.csv")
    @assert nrow(t)==96 && all(==(5792),t.limit) && all(==(8192),t.population)
    @assert all(==("reverse"),t.reset) && all(==(0.375),t.width) && all(t.accepted.==(t.mask.=="1111111"))
    @assert all(g->g.effective_J==[-0.75,0.0,0.75] && length(unique(g.graph))==1,groupby(t,:seed))
    c,n,f = [filter(:effective_J=>==(v),t) for v in (-0.75,0.0,0.75)]
    @assert c.seed==n.seed==f.seed && c.graph==n.graph==f.graph && allunique(c.seed)
    @assert isempty(intersect(c.seed,readtable(joinpath(DEST,"all.csv")).seed))
    rng = Xoshiro(260035)
    strata = [findall(==(g),n.graph) for g in unique(n.graph)]
    @assert length(strata)==4 && all(length.(strata).==8)
    indices = reduce(vcat,[rand(rng,s,8,B) for s in strata])
    rows = NamedTuple[]
    individual = NamedTuple[]

    # The first contrast measures strength averaged over the two signs. The second reverses direction.
    for k in (:accepted,:abs10,:excess_kurtosis,:signed1,:abs1,:abs50,:late,:signed_rmse,:abs_rmse,
              :volume,:seats,:first_fills,:exits,:imbalance,:sd)
        a,z,b = [Float64.(r[!,k]) for r in (c,n,f)]
        delta = (a+b)/2-z
        reverse = b-a

        # Keep every within-start contrast to show potential outliers and network heterogeneity.
        for i in eachindex(z)
            push!(individual,(;seed=n.seed[i],graph=n.graph[i],k,contrarian=a[i],neutral=z[i],
                following=b[i],strength=delta[i],direction=reverse[i]))
        end

        # Use common bootstrap indices and never divide the two signs of a matched start.
        for (comparison,v) in (("strength",delta),("direction",reverse))
            lo,hi = quantile(vec(mean(v[indices];dims=1)),[0.025,0.975])
            push!(rows,(;k,comparison,starts=length(v),contrarian=mean(a),neutral=mean(z),following=mean(b),
                change=mean(v),lo,hi,positive=count(>(0),v),negative=count(<(0),v),median=median(v)))
        end
    end
    CSV.write(joinpath(DEST,"matched.csv"),DataFrame(rows))
    CSV.write(joinpath(DEST,"by-start.csv"),DataFrame(individual))
end

# Report both analyses, with all simulated starts retained.
selection()
paired()
println("Completed the two founder comparisons and the independent set of 32 triples.")
