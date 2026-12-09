@testset "rule numbers" begin
    @test rulesignals(6426) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]
    @test rulesignals(19305) == [-1, -1, -1, 0, 0, 0, 1, 1, 1]
    @test rulesignals(377) == [1, 1, 1, 0, 0, 0, -1, -1, -1]
    @test rulenumber(fill(0, 9)) == 9841
    @test rulenumber(fill(1, 9)) == 19682
    @test rulenumber(fill(-1, 9)) == 0
    for rule in (0, 377, 6426, 9841, 19305, 19682)
        @test rulenumber(rulesignals(rule)) == rule
    end
    @test rulesignal(6426, 3) == 1
    @test rulesignal(6426, 4) == -1
    @test_throws ArgumentError rulesignals(19683)
    @test_throws ArgumentError rulesignal(6426, 5)
end

@testset "rule traits" begin
    t = ruletraits(6426)
    @test t.lean ≈ -1 / 9
    @test t.conformity ≈ 11 / 60
    @test t.hold ≈ 2 / 9
    @test t.rest == 0
    @test ruletraits(19305).conformity ≈ 0.3
    @test ruletraits(377).conformity ≈ -0.3
end
