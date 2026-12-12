@testset "rule numbers" begin
    @test rulesignals(6426, 9) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]
    @test rulesignals(19305, 9) == [-1, -1, -1, 0, 0, 0, 1, 1, 1]
    @test rulesignals(377, 9) == [1, 1, 1, 0, 0, 0, -1, -1, -1]
    @test rulenumber(fill(0, 9)) == 9841
    @test rulenumber(fill(1, 9)) == 19682
    @test rulenumber(fill(-1, 9)) == 0
    for rule in (0, 377, 6426, 9841, 19305, 19682)
        @test rulenumber(rulesignals(rule, 9)) == rule
    end
    @test rulesignal(6426, 3, 9) == 1
    @test rulesignal(6426, 4, 9) == -1
    @test_throws ArgumentError rulesignals(19683, 9)
    @test_throws ArgumentError rulesignal(6426, 5, 9)
end

@testset "rule traits" begin
    t = ruletraits(6426, 9)
    @test t.meansignal ≈ -1 / 9
    @test t.slope ≈ 11 / 60
    @test t.holdshare ≈ 2 / 9
    @test t.rest == 0
    @test ruletraits(19305, 9).slope ≈ 0.3
    @test ruletraits(377, 9).slope ≈ -0.3
end

# the allocation of one call, measured inside a function so that the boxing of a result at the top level does not count -
function allocationof(rule, b, bins)
    return (@allocated rulesignal(rule, b, bins)), (@allocated ruletraits(rule, bins))
end

@testset "rules at 3, 5, 9, and 15 bins" begin
    for bins in (3, 5, 9, 15), rule in (0, 1, div(3^bins, 2), 3^bins - 1)
        @test rulenumber(rulesignals(rule, bins)) == rule
        @test length(rulesignals(rule, bins)) == bins
    end
    @test rulesignals(0, 5) == fill(-1, 5)
    @test rulenumber(fill(0, 5)) == 121 && rulenumber(fill(1, 5)) == 242
    @test rulesignal(rulenumber([-1, 0, 1, 1, 0]), 1, 5) == 1          # entry j is bin j - 3
    traits = ruletraits(rulenumber([-1, -1, 0, 1, 1]), 5)
    @test traits.meansignal == 0.0 && traits.slope == 0.6 && traits.holdshare == 0.2 && traits.rest == 0
    @test ruletraits(19305, 9).slope == 0.3
    @test_throws ArgumentError rulesignals(243, 5)
    @test_throws ArgumentError rulesignals(0, 4)
    @test_throws ArgumentError rulesignals(0, 41)
    @test_throws ArgumentError rulenumber(zeros(Int64, 4))
    @test_throws ArgumentError rulesignal(0, 3, 5)
    allocationof(6426, 0, 9)                                            # compile before measuring
    @test allocationof(6426, 0, 9) == (0, 0)
end
