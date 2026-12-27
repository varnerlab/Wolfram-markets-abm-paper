# Compare the same starts before and after independently redrawing repeat decisions.
include("../analysis.jl")
const MEM = joinpath(OUT,"memory")

# Preserve all four observations at a start in every bootstrap resample.
function compare_memory()
    t = CSV.read(joinpath(MEM,"attempts.csv"),DataFrame;ntasks=1,stringtype=String)
    plan = CSV.read(joinpath(MEM,"plan.csv"),DataFrame;ntasks=1,stringtype=String)
    @assert nrow(plan)==nrow(t)==32 && isequal(t[:,names(plan)],plan)
    repeat = prepare(t;arms=ARMS[[1,3]])
    fixed = CSV.read(joinpath(OUT,"measured.csv"),DataFrame;ntasks=1,stringtype=String)
    filter!(r->r.case_index<=16 && r.effective_J!=0,fixed)
    @assert fixed.seed==repeat.seed && fixed.arm==repeat.arm && fixed.graph==repeat.graph
    CSV.write(joinpath(MEM,"measured.csv"),repeat)
    CSV.write(joinpath(MEM,"failures.csv"),check_counts(repeat))
    rows = NamedTuple[]
    signals = [:repeat_observed,:repeat_expected,:repeat_error,:first_observed,:first_expected,:queries_min,
        :fresh_min,:moderate_share,:repeat_share,:abs10,:abs1,:abs50,:late,:signed1,:excess_kurtosis,
        :sd,:seats,:volume,:first_fills,:exits,:imbalance,:fresh_imbalance,:accepted]
    c = findall(==("contrarian"),fixed.arm)
    f = findall(==("following"),fixed.arm)
    @assert fixed.seed[c]==fixed.seed[f] && length(c)==16
    ix = indices(fixed[c,:])

    # An interaction measures the change in the following-minus-contrarian difference.
    for key in signals
        a,b = Float64.(fixed[!,key]),Float64.(repeat[!,key])

        # Report the two signs separately, the within-start average and the interaction.
        for (arm,u,v) in (("contrarian",a[c],b[c]),("following",a[f],b[f]),
                ("average",(a[c]+a[f])/2,(b[c]+b[f])/2),("difference",a[f]-a[c],b[f]-b[c]))
            delta = v-u
            lo,hi = quantile(vec(mean(delta[ix];dims=1)),[0.025,0.975])
            push!(rows,(;key,arm,n=length(u),fixed=mean(u),redraw=mean(v),change=mean(delta),
                lo,hi,positive=count(>(0),delta),negative=count(<(0),delta)))
        end
    end
    CSV.write(joinpath(MEM,"effects.csv"),DataFrame(rows))
    curves(fixed,repeat,c,f,ix)
    println("Verified 16 four-way comparisons on 4 graphs.")
end

# Reconstruct signed and absolute autocorrelations from each six-session file independently.
function lag_matrix(r)
    t = CSV.read(r.output,DataFrame;ntasks=1)
    g = diff(log.(reshape(t.price,390,6));dims=1) # one minute separates consecutive within-session closes
    s = zeros(50,2)

    # Use the full within-session variance and all available pairs at each lag.
    for (col,y) in pairs((g,abs.(g)))
        u = y.-mean(y)
        v = mean(abs2,u)

        # Drop lag k observations at each session boundary.
        for k in 1:50
            s[k,col] = sum(u[i,d]*u[i+k,d] for d in 1:6 for i in 1:389-k)/(6*(389-k)*v)
        end
    end
    @assert all(isapprox.([s[1,1],s[1,2],s[10,2],s[50,2]],[r.signed1,r.abs1,r.abs10,r.abs50];atol=1e-11))
    return s
end

# First average the two signs within each start. Then resample matched starts by graph.
function curves(fixed,repeat,c,f,ix)
    x,y = [cat(lag_matrix.(collect(eachrow(t)))...;dims=3) for t in (fixed,repeat)]
    rows = NamedTuple[]

    # Use the same bootstrap draws and pairing at every lag for both kinds of growth rate.
    for (col,kind) in pairs((:signed,:absolute)), k in 1:50
        a,b = [(m[k,col,c]+m[k,col,f])/2 for m in (x,y)]
        diff = b-a
        lo,hi = quantile(vec(mean(diff[ix];dims=1)),[0.025,0.975])
        push!(rows,(;kind,k,n=length(a),fixed=mean(a),redraw=mean(b),change=mean(diff),lo,hi))
    end
    CSV.write(joinpath(MEM,"curves.csv"),DataFrame(rows))
end

# Require both experiments to have finished before comparing the cohorts.
if abspath(PROGRAM_FILE)==@__FILE__
    compare_memory()
end
