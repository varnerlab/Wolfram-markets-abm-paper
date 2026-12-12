@testset "reference runs: nine bins, intentions read, any price" begin
    for case in referencecases()
        saved = loadrun(joinpath(@__DIR__, "reference", case.name))
        run = referencerun(case)
        @test isequal(run.record, saved.record)
        @test run.colorcounts == saved.colorcounts
        @test isequal(run.leavers, saved.leavers)
        @test length(run.snapshots) == length(saved.snapshots)
        for k in eachindex(run.snapshots)
            for field in (:step, :colors, :cash, :holdings, :age, :rules, :pricesensitive)
                @test getfield(run.snapshots[k], field) == getfield(saved.snapshots[k], field)
            end
        end
    end
end
