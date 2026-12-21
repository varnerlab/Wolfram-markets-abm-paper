# Check the six SPY medians in Supplementary Table S2 without exporting market data.
include(joinpath(@__DIR__, "..", "Include.jl"))

# Accept a local table of minute starts in New York time and split-adjusted closing prices.
function spybenchmark(path)

    # Select the study dates from either the original dataset or an equivalent two-column CSV.
    if endswith(lowercase(path), ".jld2")
        bars = JLD2.load(path, "dataset")
    else

        # CSV timestamps are local ISO date-times without a time zone suffix.
        bars = CSV.read(path, DataFrame; types=Dict(:timestamp => DateTime, :close => Float64))
    end
    keep = Date(2026, 4, 27) .<= Date.(bars.timestamp) .<= Date(2026, 11, 13)
    stamps, closes = bars.timestamp[keep], bars.close[keep]
    @assert length(stamps) == 141 * 390 && issorted(stamps)
    @assert all(x -> isfinite(x) && x > 0, closes)

    # Each observation is a one-minute change between two closes in the same regular session.
    days = daygrowthrates(stamps, closes)
    @assert length(days) == 141
    for day in 1:141

        # The first and last bars start at 09:30 and 15:59 respectively.
        first_bar = 390 * (day - 1) + 1 # index of the first bar in this session
        session = stamps[first_bar:first_bar+389]
        @assert Time(first(session)) == Time(9, 30) && Time(last(session)) == Time(15, 59)
        @assert all(==(Minute(1)), diff(session))
    end

    # Pool within-session changes over six consecutive trading days, advancing one day at a time.
    windows = NamedTuple[]
    for start in 1:length(days)-5
        block = days[start:start+5] # six sessions per window
        push!(windows, (; signed1=pooledautocorrelation(block, 1),
            abs1=pooledautocorrelation(block, 1; absolute=true),
            abs10=pooledautocorrelation(block, 10; absolute=true),
            abs50=pooledautocorrelation(block, 50; absolute=true),
            excess_kurtosis=excesskurtosis(block),
            sd_per_year=volatility(block) * 252 * 390)) # convert a log return to growth per trading year
    end

    # Check unrounded medians against the archived summary and print only aggregate statistics.
    benchmark = joinpath(@__DIR__, "results", "policy-timing", "julia-1.13.5", "spy-benchmark.csv")
    expected = Dict(row.metric => row.median for row in CSV.File(benchmark))
    @assert length(windows) == 136
    for metric in keys(first(windows))
        value = median([row[metric] for row in windows])
        println(metric, " = ", value)
        @assert isapprox(value, expected[String(metric)]; atol=1e-10, rtol=1e-10)
    end
end

# The person running this optional check supplies a locally accessible data file.
if abspath(PROGRAM_FILE) == @__FILE__
    spybenchmark(only(ARGS))
end
