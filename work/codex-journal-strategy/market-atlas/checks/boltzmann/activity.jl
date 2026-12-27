# Connect the probability of taking a step to observed first decisions and the recorded trade categories.
using CSV, DataFrames, Statistics, Random
const DIR = "checks/boltzmann"
table(file) = CSV.read(file,DataFrame;ntasks=1,stringtype=String)

# Recover observed movement among founders on their first use of a moderate nonzero signal.
function measured(r)
    d = table(replace(r.output,".csv.gz"=>"-decisions.csv"))
    x = filter(a->a.h==0 && a.visit==1 && abs(a.bin)==1,d) # include warm-up to count every founder's first use
    @assert nrow(x)==12 && sum(x.n)>0
    steps = sum(x.n[x.move.!=0])
    prop = steps/sum(x.n)
    expected = 2cosh(r.effective_J/2)/(1+2cosh(r.effective_J/2))
    t = table(r.output)
    @assert t.minute==1:2340 && t.purchases+t.sales==t.first_fills+t.rapid+t.later
    @assert mean(t.purchases+t.sales)≈r.volume && mean(t.trading)≈r.seats
    @assert all(t.trading.<=t.purchases.+t.sales.<=60 .*t.trading)
    return (;seed=r.seed,graph=r.graph,arm=r.arm,prop,expected,steps,queries=sum(x.n),
        first=mean(t.first_fills),rapid=mean(t.rapid),later=mean(t.later),trades=r.volume,
        seats=r.seats,per_seat=r.volume/r.seats)
end

# Fold both signs together after calculating the two separate comparisons.
function compare()
    t = table("checks/entropy/measured.csv")
    @assert nrow(t)==96 && all(==(5792),t.limit) && all(r->startswith(r.output,"checks/entropy/paths/"),eachrow(t))
    x = DataFrame(measured.(collect(eachrow(t))))
    CSV.write(joinpath(DIR,"activity.csv"),x)
    c,z,f = [filter(:arm=>==(a),x) for a in ("contrarian","neutral","following")]
    @assert c.seed==z.seed==f.seed && nrow(z)==32
    rng = Xoshiro(260035)
    groups = [findall(==(g),z.graph) for g in unique(z.graph)]
    index = reduce(vcat,[rand(rng,g,8,20000) for g in groups])
    results = NamedTuple[]

    # A repeated fill occurs one second after the previous fill of the same investor.
    for key in (:prop,:expected,:first,:rapid,:later,:trades,:seats,:per_seat)
        v = z[!,key]

        # Resample starts within network for each difference.
        for (arm,u) in (("contrarian",c[!,key]),("following",f[!,key]),("mean",(c[!,key]+f[!,key])/2))
            delta = u.-v
            lo,hi = quantile(vec(mean(delta[index];dims=1)),[0.025,0.975])
            push!(results,(;key,arm,neutral=mean(v),other=mean(u),difference=mean(delta),lo,hi,
                positive=count(>(0),delta),negative=count(<(0),delta)))
        end
    end
    out = DataFrame(results)
    CSV.write(joinpath(DIR,"trade-effects.csv"),out)
    gap(k) = only(out.difference[(out.key.==k).&(out.arm.=="mean")])
    @assert gap(:first)+gap(:rapid)+gap(:later)≈gap(:trades)
    println("Share of mean volume change due to consecutive fills ",gap(:rapid)/gap(:trades))
    println("Starts with more trades under both signs ",count((c.trades.>z.trades).&(f.trades.>z.trades)))
    println("Starts with more active seats under both signs ",count((c.seats.>z.seats).&(f.seats.>z.seats)))
end
compare()
