@testset "archived records and dealer-only runs for the five reference markets" begin
    for case in referencecases()
        saved = loadrun(joinpath(@__DIR__, "reference", case.name))
        run = referencerun(case)
        # Before the first direct match the two execution rules give the same path.
        firstmatch = findfirst(>(0), saved.record.matched)
        @test !isnothing(firstmatch)
        before = 1:(firstmatch - 1)
        @test isequal(run.record[before, :], saved.record[before, :])
        @test run.colorcounts[before, :] == saved.colorcounts[before, :]
        @test run.record.buys[firstmatch] == saved.record.buys[firstmatch]
        @test run.record.sells[firstmatch] == saved.record.sells[firstmatch]
        @test all(iszero, run.record.matched)
        @test all(abs.(run.record.dealer) .<= run.record.filled)
        @test all(iseven, run.record.filled .- run.record.dealer)
        initial = smallmarket(; case.market...).dealer
        shares = initial.shares .- cumsum(run.record.dealer)
        @test minimum(shares) >= 1
        @test all(isapprox.(run.record.price, (initial.cash * initial.shares) ./ shares.^2; rtol = 1e-10))

        # Replaying each dealer-only market reproduces its trades, rules and budgets.
        replay = referencerun(case)
        @test isequal(run.record, replay.record)
        @test run.colorcounts == replay.colorcounts
        @test isequal(run.leavers, replay.leavers)
        @test length(run.snapshots) == length(replay.snapshots) == length(saved.snapshots)
        for k in eachindex(run.snapshots)
            for field in (:step, :colors, :cash, :holdings, :age, :rules, :pricesensitive)
                @test getfield(run.snapshots[k], field) == getfield(replay.snapshots[k], field)
            end
        end
    end
end
