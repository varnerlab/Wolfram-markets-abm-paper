# Check whether carrying the last price across empty minutes explains the pilot result.
using CSV, DataFrames # read complete baseline and intervention histories
using Statistics # pooled centering across six sessions

# Require trading at both closes for each growth rate and preserve exact calendar lags.
function active_statistic(path)
    t = CSV.read(path,DataFrame;ntasks=1,select=[:price,:purchases,:sales])
    traded = reshape((t.purchases.+t.sales).>0,390,6)
    ok = traded[1:end-1,:].&traded[2:end,:]
    a = abs.(diff(log.(reshape(t.price,390,6));dims=1)) # elapsed time is one minute
    u = a.-mean(a[ok])
    valid = ok[1:end-10,:].&ok[11:end,:] # both growth rates have two traded closes
    cross = u[1:end-10,:].*u[11:end,:]
    return (;abs10_active=mean(cross[valid])/mean(abs2,u[ok]),pairs=count(valid))
end

# Rebuild the comparison without altering any qualification decision.
function assess_active()
    root = joinpath("checks","baseline","pilot")
    t = CSV.read(joinpath(root,"histories.csv"),DataFrame;ntasks=1)
    data = hcat(select(t,[:seed,:arm,:abs10,:empty_minutes]),DataFrame(active_statistic.(t.output)))
    full = filter(:empty_minutes=>iszero,data)
    @assert isapprox(full.abs10,full.abs10_active;atol=1e-10)
    CSV.write(joinpath(root,"active.csv"),data)
    @assert all(g->g.arm==["base","choice","wide","both"],groupby(data,:seed))
    x = reshape(data.abs10_active,4,64)
    low = x[1,:].-x[2,:]
    high = x[3,:].-x[4,:]
    println("Reversal change at the original width ",mean(low)," positive in ",count(>(0),low)," starts.")
    println("Reversal change averaged across widths ",mean((low.+high)./2))
    println("Minimum retained pairs per market ",minimum(data.pairs)," of ",6*379)
end

# Keep this post hoc check separate from the original seven statistics.
assess_active()
