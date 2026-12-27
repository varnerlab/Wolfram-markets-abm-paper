# Inspect all four conditions for interruptions in trading and sensitivity to a single start.
using CSV, DataFrames # raw prices and paired histories
using Statistics # within-start comparisons and sample variability
const OUTPUT_DIR = joinpath("checks","baseline","pilot")

# Diagnose unusually high fourth moments without removing starts from the main comparison.
function quality()
    t = CSV.read(joinpath(OUTPUT_DIR,"histories.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
    p = CSV.read(joinpath(OUTPUT_DIR,"contrasts.csv"),DataFrame;ntasks=1)
    rows = NamedTuple[]

    # Record empty trading minutes and each failure type for every intervention.
    for g in groupby(t,:arm)
        counts = [count(mask->mask[i]=='1',g.mask) for i in 1:7]
        push!(rows,(;arm=first(g.arm),starts=nrow(g),passes=count(g.accepted),empty_markets=count(>(0),g.empty_minutes),
            empty_minutes=sum(g.empty_minutes),max_empty=maximum(g.empty_minutes),max_kurt=maximum(g.excess_kurtosis),
            median_kurt=median(g.excess_kurtosis),median_abs10=median(g.abs10),median_signed=median(g.signed1),
            kurt_ok=counts[1],signed1_ok=counts[2],abs1_ok=counts[3],abs10_ok=counts[4],
            abs50_ok=counts[5],signed_curve_ok=counts[6],abs_curve_ok=counts[7]))
    end
    CSV.write(joinpath(OUTPUT_DIR,"quality.csv"),DataFrame(rows))
    effects = NamedTuple[]

    # Drop one whole start at a time while continuing to give the four settings equal weight.
    for (metric,contrast) in (("abs10","policy"),("excess_kurtosis","width"),("abs10","interaction"),("excess_kurtosis","interaction"))
        g = filter(:metric=> ==(metric),p)
        @assert nrow(g)==64 && allunique(g.seed)
        values = Float64[]
        sizes = Int[]

        # Recalculate both the estimate and the padded planning count for each omission.
        for k in 1:64
            other = groupby(g[Not(k),:],:graph)
            push!(values,mean(mean(b[!,contrast]) for b in other))
            variance = mean(var(b[!,contrast]) for b in other)
            half = metric=="abs10" ? 0.010 : 1.0
            push!(sizes,16ceil(Int,(1.96*1.25/half)^2*variance/16)) # whole batches of 16
        end
        push!(effects,(;metric,contrast,min_mean=minimum(values),max_mean=maximum(values),
            min_padded=minimum(sizes),max_padded=maximum(sizes)))
    end
    CSV.write(joinpath(OUTPUT_DIR,"sensitivity.csv"),DataFrame(effects))
    show(stdout,select(first(sort(t,:excess_kurtosis;rev=true),5),:seed,:arm,:excess_kurtosis,:empty_minutes,:signed1,:abs10,:sd);allcols=true)
end

# Preserve the full ledger and save the diagnostics separately.
quality()
