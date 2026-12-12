@testset "rule numbers" begin
    @test rulesignals(6426, 9, 1) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]
    @test rulesignals(19305, 9, 1) == [-1, -1, -1, 0, 0, 0, 1, 1, 1]
    @test rulesignals(377, 9, 1) == [1, 1, 1, 0, 0, 0, -1, -1, -1]
    @test rulenumber(fill(0, 9), 1) == 9841
    @test rulenumber(fill(1, 9), 1) == 19682
    @test rulenumber(fill(-1, 9), 1) == 0
    for rule in (0, 377, 6426, 9841, 19305, 19682)
        @test rulenumber(rulesignals(rule, 9, 1), 1) == rule
    end
    @test rulesignal(6426, 3, 9, 1) == 1
    @test rulesignal(6426, 4, 9, 1) == -1
    @test_throws ArgumentError rulesignals(19683, 9, 1)
    @test_throws ArgumentError rulesignal(6426, 5, 9, 1)
end

@testset "rule traits" begin
    t = ruletraits(6426, 9, 1)
    @test t.meansignal ≈ -1 / 9
    @test t.slope ≈ 11 / 60
    @test t.holdshare ≈ 2 / 9
    @test t.rest == 0
    @test ruletraits(19305, 9, 1).slope ≈ 0.3
    @test ruletraits(377, 9, 1).slope ≈ -0.3
end

# the allocation of one call, measured inside a function so that the boxing of a result at the top level does not count -
function allocationof(rule, b, bins, maxstep)
    return (@allocated rulesignal(rule, b, bins, maxstep)), (@allocated ruletraits(rule, bins, maxstep))
end

@testset "rules at 3, 5, 9, and 15 bins" begin
    for bins in (3, 5, 9, 15), rule in (0, 1, div(3^bins, 2), 3^bins - 1)
        @test rulenumber(rulesignals(rule, bins, 1), 1) == rule
        @test length(rulesignals(rule, bins, 1)) == bins
    end
    @test rulesignals(0, 5, 1) == fill(-1, 5)
    @test rulenumber(fill(0, 5), 1) == 121 && rulenumber(fill(1, 5), 1) == 242
    @test rulesignal(rulenumber([-1, 0, 1, 1, 0], 1), 1, 5, 1) == 1          # entry j is bin j - 3
    traits = ruletraits(rulenumber([-1, -1, 0, 1, 1], 1), 5, 1)
    @test traits.meansignal == 0.0 && traits.slope == 0.6 && traits.holdshare == 0.2 && traits.rest == 0
    @test ruletraits(19305, 9, 1).slope == 0.3
    @test_throws ArgumentError rulesignals(243, 5, 1)
    @test_throws ArgumentError rulesignals(0, 4, 1)
    @test_throws ArgumentError rulesignals(0, 41, 1)
    @test_throws ArgumentError rulenumber(zeros(Int64, 4), 1)
    @test occursin("number of signals", errormessage(() -> rulenumber(zeros(Int64, 4), 1)))   # the message names the number of signals
    @test_throws ArgumentError rulesignal(0, 3, 5, 1)
    allocationof(6426, 0, 9, 1)                                         # compile before measuring
    @test allocationof(6426, 0, 9, 1) == (0, 0)
    allocationof(2930, 2, 5, 2)
    @test allocationof(2930, 2, 5, 2) == (0, 0)                         # the largest step 2 allocates nothing either

    # both ends of the range: 1 bin is rejected, 39 bins is the largest number of bins with the largest step 1, and
    # 3^5 = 243 is one past the largest rule number at 5 bins -
    @test SocialGraphMarkets._rulepowers(39, 1) == [3^k for k in 0:39]  # the powers of three, 3^0 to 3^39
    @test SocialGraphMarkets._rulepowers(5, 2) == [1, 5, 25, 125, 625, 3125]
    @test_throws ArgumentError rulesignals(0, 1, 1)
    @test rulenumber(rulesignals(3^39 - 1, 39, 1), 1) == 3^39 - 1       # the largest rule number at 39 bins, Buy at every bin
    @test_throws ArgumentError ruletraits(243, 5, 1)
    @test_throws ArgumentError rulesignal(243, 0, 5, 1)
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 1, maxstep = 1, rules = Dict(-1 => 0, 0 => 0, 1 => 0)))
end

@testset "rule numbers with a largest step" begin
    @test rulesignals(2930, 5, 2) == [-2, -1, 0, 1, 2]
    @test rulenumber([-2, -1, 0, 1, 2], 2) == 2930
    @test rulenumber(fill(-2, 5), 2) == 0 && rulenumber(fill(0, 5), 2) == 1562 && rulenumber(fill(2, 5), 2) == 3124
    @test rulesignal(2930, 2, 5, 2) == 2 && rulesignal(2930, -1, 5, 2) == -1
    @test rulesignals(6426, 9, 1) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]            # the largest step 1 is the package before
    for (maxstep, bins) in ((2, 3), (2, 27), (3, 3), (3, 21))
        last = (2 * maxstep + 1)^bins - 1
        @test rulesignals(last, bins, maxstep) == fill(maxstep, bins) && rulenumber(fill(maxstep, bins), maxstep) == last
        @test rulesignals(0, bins, maxstep) == fill(-maxstep, bins)
        @test_throws ArgumentError rulesignals(last + 1, bins, maxstep)
    end
    @test rulenumber(fill(2, 27), 2) == 7450580596923828124

    # interior rule numbers at the largest number of bins of each largest step: the rule number that holds at every bin,
    # and two fixed rule numbers, each of which has every signal from -maxstep to maxstep at some bin -
    for (maxstep, bins, others) in ((2, 27, (1234567890123456789, 6000000000000000001)), (3, 21, (123456789012345678, 543210987654321098)))
        last = (2 * maxstep + 1)^bins - 1
        @test rulesignals(div(last, 2), bins, maxstep) == zeros(Int64, bins)
        for rule in others
            @test sort(unique(rulesignals(rule, bins, maxstep))) == collect(-maxstep:maxstep)
        end
        for rule in (div(last, 2), others...)
            @test rulenumber(rulesignals(rule, bins, maxstep), maxstep) == rule
        end
    end
    @test_throws ArgumentError rulesignals(0, 29, 2)                            # 5^29 does not fit in an Int64
    @test_throws ArgumentError rulesignals(0, 41, 1)
    @test_throws ArgumentError rulesignals(0, 5, 0)
    @test_throws ArgumentError rulesignal(2930, 0, 5, 1)                        # rule 2930 needs the largest step 2
    @test_throws ArgumentError rulenumber([-2, 0, 3, 0, 0], 2)                  # a signal outside -2 to 2
    t = ruletraits(2930, 5, 2)
    @test t.meansignal == 0.0 && t.slope == 1.0 && t.holdshare == 0.2 && t.rest == 0
    @test ruletraits(3124, 5, 2).meansignal == 2.0 && ruletraits(1562, 5, 2).holdshare == 1.0
end
