# ------------------------------------------------------------------------------------------------ #
# test_spy.jl
#
# Tests the SPY statistics script on made-up bars. Included by `studies/test/runtests.jl`.
# ------------------------------------------------------------------------------------------------ #

include(joinpath(@__DIR__, "..", "pilots", "spy-statistics.jl"))

@testset "spy-statistics" begin

    # made-up bars: 3 days of 390 bars and one short day of 210 bars
    stamps = DateTime[]
    for (day, bars) in [(2, 390), (3, 390), (6, 390), (7, 210)]
        for k in 0:(bars - 1)
            push!(stamps, DateTime(2025, 1, day, 9, 30) + Minute(k))
        end
    end
    path = joinpath(mktempdir(), "bars.jld2")
    jldsave(path; dataset = DataFrame(timestamp = stamps, close = 100.0 .+ rand(Xoshiro(2), length(stamps))))

    tables = spytables(path)
    @test nrow(tables.facts) == 2
    @test all(tables.facts.label .== "SPY")
    @test tables.facts.block == [1, 10]
    @test tables.facts.n == [1376, 134]
    @test nrow(tables.acf) == 200
end
