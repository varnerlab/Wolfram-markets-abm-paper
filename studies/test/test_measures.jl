@testset "measures" begin
    @test growthrates([100.0, 110.0, 99.0]) ≈ [log(1.1), log(0.9)]
    @test blocksums([1.0, 2.0, 3.0, 4.0, 5.0], 2) == [3.0, 7.0]

    stamps = [DateTime(2025, 1, 2, 9, 30), DateTime(2025, 1, 2, 9, 31), DateTime(2025, 1, 2, 9, 32),
        DateTime(2025, 1, 3, 9, 30), DateTime(2025, 1, 3, 9, 31)]
    days = daygrowthrates(stamps, [100.0, 101.0, 102.0, 200.0, 202.0])
    @test length(days) == 2 && length(days[1]) == 2 && length(days[2]) == 1   # no growth rate across the night
    @test days[1] ≈ [log(1.01), log(102 / 101)] && days[2] ≈ [log(1.01)]

    @test volatility([[-1.0, -1.0], [1.0, 1.0]]) == 1.0
    @test excesskurtosis([[-1.0, -1.0, 1.0, 1.0]]) == -2.0
    @test zeroshare([[0.0, 1.0], [0.0, -1.0]]) == 0.5
    @test tailshare([vcat(zeros(98), [10.0, -10.0])], 3.0) == 0.02
    @test hillindex([[8.0, -4.0, 2.0, -1.0]], 0.5) ≈ 2 / (3 * log(2))
    @test isnan(hillindex([[1.0, 0.0, 0.0, 0.0]], 0.25))

    @test pooledautocorrelation([[1.0, -1.0, 1.0, -1.0]], 1) == -1.0
    @test pooledautocorrelation([[1.0, 1.0], [-1.0, -1.0]], 1) == 1.0     # pairs inside one day only
    @test isnan(pooledautocorrelation([[1.0, -1.0], [1.0, -1.0]], 2))     # no pair at this lag
    @test isnan(pooledautocorrelation([[3.0, 3.0, 3.0]], 1))              # the price never moves
    @test pooledautocorrelation([[1.0, -1.0, 1.0, -1.0]], 1; absolute = true) |> isnan   # every absolute value is 1
    @test autocorrelation([1.0, -1.0, 1.0, -1.0], 1) == -1.0

    facts = stylizedfacts([randn(Xoshiro(1), 50_000)])
    @test abs(facts.kurtosis) < 0.2 && facts.acfmax < 0.03 && abs(facts.absacf10) < 0.03
    @test isrealistic(facts) == false                                     # independent normal growth rates
    @test isrealistic(stylizedfacts([fill(0.0, 1000)])) == false          # NaN statistics give false
    @test stylizedfacts([randn(Xoshiro(1), 1000)]; block = 10).n == 100
    row = factsrow("normal", 1, facts)
    @test row.label == "normal" && row.block == 1 && row.realistic == false && row.kurtosis == facts.kurtosis
    @test nrow(acftable([randn(Xoshiro(1), 1000)]; lags = 1:5)) == 5

    # made-up bars: 3 days of 390 bars and one short day of 210 bars
    stamps = DateTime[]
    for (day, bars) in [(2, 390), (3, 390), (6, 390), (7, 210)]
        for k in 0:(bars - 1)
            push!(stamps, DateTime(2025, 1, day, 9, 30) + Minute(k))
        end
    end
    path = joinpath(mktempdir(), "bars.jld2")
    jldsave(path; dataset = DataFrame(timestamp = stamps, close = 100.0 .+ rand(Xoshiro(2), length(stamps))))
    @test length.(spydays(path)) == [389, 389, 389, 209]
    @test_throws ArgumentError spydays("")
    @test_throws ArgumentError spydays(joinpath(mktempdir(), "missing.jld2"))

    @test halfreturnstep([100.0, 100.0, 50.0, 60.0, 70.0, 76.0, 90.0], 100.0, 3) == 3
    @test ismissing(halfreturnstep([100.0, 100.0, 50.0, 40.0, 30.0], 100.0, 3))
    @test loglogslope([1.0, 2.0, 4.0], [8.0, 4.0, 2.0]) ≈ -1.0
end
