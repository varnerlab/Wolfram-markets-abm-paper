@testset "policy" begin
    policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, maxstep = 1, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)))
    @test policy(0, 3) == 1
    @test policy.table[1, :] == fill(0, 9)        # the Sell end returns to color 0
    @test policy.table[5, :] == fill(0, 9)        # the Buy end returns to color 0
    @test policy.table[3, 8] == 1                 # color 0, bin 3: Buy moves to color 1
    @test_throws ArgumentError policy(2, 0)       # an end has no signal
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 4, bins = 9, maxstep = 1, rules = Dict(0 => 1)))
    @test policytraits(policy).slope ≈ 11 / 60
end

@testset "entry mix" begin
    uniform = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test all(uniform.chances .≈ 1 / 3)
    buy = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.5, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test buy.chances[2, 5, 3] ≈ exp(0.5) / (exp(-0.5) + 1 + exp(0.5))   # color 0, bin 0, Buy
    @test size(buy.chances) == (3, 9, 3) && all(sum(buy.chances, dims = 3) .≈ 1)
    rng = Xoshiro(1)
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)), 0) == 19682
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = -1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)), 0) == 0
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0)), 0) == 9841
    conformist = rulesignals(drawrule(rng, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 1000.0, hold = 0.0, pricesensitive = 0.0)), 0), 9, 1)
    @test conformist[1:4] == fill(-1, 4) && conformist[6:9] == fill(1, 4)
    @test !any(isnan, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 1000.0, conformity = -1000.0, hold = 1000.0, pricesensitive = 0.0)).chances)
    rules = [drawrule(Xoshiro(k), uniform, 0) for k in 1:20_000]
    @test abs(sum(ruletraits(r, 9, 1).meansignal for r in rules) / 20_000) < 0.01
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.5))
end

@testset "entry mix with settings per middle color" begin
    rng = Xoshiro(2)
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = Dict(-1 => -1000.0, 0 => 0.0, 1 => 1000.0), conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test mix.lean[1] == 1000.0 && mix.conformity == Dict(-1 => 0.0, 0 => 0.0, 1 => 0.0)   # one number serves every middle color
    @test all(mix.chances[2, :, :] .≈ 1 / 3)                         # color 0 draws uniformly
    @test drawrule(rng, mix, -1) == 0 && drawrule(rng, mix, 1) == 19682
    policy = drawpolicy(rng, mix)
    @test policy.colors == 5 && policy.rules[-1] == 0 && policy.rules[1] == 19682
    @test_throws ArgumentError drawrule(rng, mix, 2)                   # color 2 is an end, not a middle color
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = Dict(0 => 0.0), conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    three = build(MyEntryMixModel, (colors = 3, bins = 9, maxstep = 1, lean = 0.3, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test size(three.chances) == (1, 9, 3)                             # three colors: one middle color
end

@testset "entry-mix settings: any real number, and only finite numbers" begin
    base = (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)
    for name in (:lean, :conformity, :hold), bad in (NaN, Inf, -Inf)
        @test_throws ArgumentError build(MyEntryMixModel, merge(base, NamedTuple{(name,)}((bad,))))
        @test_throws ArgumentError build(MyEntryMixModel, merge(base, NamedTuple{(name,)}((Dict(-1 => 0.0, 0 => bad, 1 => 0.0),))))
    end
    message = errormessage(() -> build(MyEntryMixModel, merge(base, (conformity = NaN,))))
    @test occursin("conformity", message) && occursin("NaN", message)
    whole = build(MyEntryMixModel, merge(base, (lean = 0, conformity = 1, hold = 0)))   # whole numbers
    @test whole.lean == Dict(-1 => 0.0, 0 => 0.0, 1 => 0.0) && whole.conformity isa Dict{Int64, Float64}
    @test whole.chances == build(MyEntryMixModel, merge(base, (conformity = 1.0,))).chances
    mixed = build(MyEntryMixModel, merge(base, (lean = Dict(-1 => -0.2, 0 => 0, 1 => 0.2),)))   # Julia types this Dict as Dict{Int64, Real}
    @test mixed.lean == Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2) && mixed.lean isa Dict{Int64, Float64}
    @test build(MyEntryMixModel, merge(base, (hold = Dict(-1 => 1, 0 => 0, 1 => 1),))).hold[1] === 1.0
    for bad in (NaN, Inf, -0.1, 1.5)                                   # the chance pricesensitive is a number from 0 to 1
        @test_throws ArgumentError build(MyEntryMixModel, merge(base, (pricesensitive = bad,)))
    end
    @test occursin("NaN", errormessage(() -> build(MyEntryMixModel, merge(base, (pricesensitive = NaN,)))))
    @test build(MyEntryMixModel, merge(base, (pricesensitive = 1.0,))).pricesensitive == 1.0
end

@testset "a policy and an entry mix at 5 bins" begin
    policy = build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 1, rules = Dict(-1 => 121, 0 => 225, 1 => 121)))
    @test size(policy.table) == (5, 5)
    @test policy(0, 1) == 1 && policy(-1, 2) == 0                       # rule 225 is [-1, -1, 0, 1, 1]; rule 121 holds
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 1, lean = 0.3, conformity = 2.0, hold = 0.1, pricesensitive = 0.0))
    @test size(mix.chances) == (3, 5, 3)
    @test all(isapprox.(sum(mix.chances; dims = 3), 1.0))
    @test mix.chances[2, 5, 3] / mix.chances[2, 5, 1] ≈ exp(2 * (0.3 + 2.0 * 1.0))   # color 0, bin 2: b / B = 1
    @test mix.chances[2, 4, 3] / mix.chances[2, 4, 1] ≈ exp(2 * (0.3 + 2.0 * 0.5))   # color 0, bin 1: b / B = 1 / 2
    @test all(0 .<= [drawrule(Xoshiro(k), mix, 0) for k in 1:200] .< 243)
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, bins = 4, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
end

@testset "a policy and an entry mix with the largest step 2" begin
    policy = build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 2930, 0 => 2930, 1 => 2930)))
    @test policy.maxstep == 2 && policy(0, 2) == 2 && policy(1, -2) == -2
    @test policy.table[3, :] == [-2, -1, 0, 1, 2]     # color 0 moves by the signal
    @test policy.table[4, :] == [-1, 0, 1, 2, 2]      # color 1 with the signal 2 stops at the Buy end
    @test policy.table[2, :] == [-2, -2, -1, 0, 1]    # color -1 with the signal -2 stops at the Sell end
    @test policy.table[1, :] == fill(0, 5) && policy.table[5, :] == fill(0, 5)
    @test build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 3, rules = Dict(-1 => 0, 0 => 0, 1 => 0))).maxstep == 3
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 4, rules = Dict(-1 => 0, 0 => 0, 1 => 0)))   # above 2K - 1
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 0, rules = Dict(-1 => 0, 0 => 0, 1 => 0)))
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 3, bins = 5, maxstep = 2, rules = Dict(0 => 0)))

    # the rule numbers of five bins run from 0 to 5^5 - 1 = 3124 with the largest step 2, and from 0 to 3^5 - 1 = 242
    # with the largest step 1 -
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 0, 0 => 3125, 1 => 0)))   # one past the last
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 0, 0 => -1, 1 => 0)))
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 1, rules = Dict(-1 => 0, 0 => 243, 1 => 0)))    # one past the last
    @test build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 3124, 0 => 3124, 1 => 3124))).rules[0] == 3124

    settings = (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)
    uniform = build(MyEntryMixModel, settings)
    @test size(uniform.chances) == (3, 5, 5) && all(uniform.chances .≈ 1 / 5)
    conformist = build(MyEntryMixModel, merge(settings, (conformity = 2.0,)))
    @test conformist.chances[2, 5, :] ≈ exp.(-2:2) ./ sum(exp.(-2:2))      # color 0, bin B: 0.012, 0.032, 0.086, 0.234, 0.636
    @test conformist.chances[2, 3, :] ≈ fill(1 / 5, 5)                     # bin 0: the conformity does not act
    rng = Xoshiro(1)
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (lean = 1000.0,))), 0) == 3124
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (lean = -1000.0,))), 0) == 0
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (hold = 1000.0,))), 0) == 1562
    @test rulesignals(drawrule(rng, build(MyEntryMixModel, merge(settings, (conformity = 1000.0,))), 0), 5, 2)[[1, 2, 4, 5]] == [-2, -2, 2, 2]
    drawn = [rulesignals(drawrule(rng, uniform, 0), 5, 2) for k in 1:20_000]
    @test all(a -> abs(count(==(a), reduce(vcat, drawn)) / 100_000 - 0.2) < 0.01, -2:2)
    @test_throws ArgumentError build(MyEntryMixModel, merge(settings, (colors = 3,)))
end

@testset "the chances at the largest step 1 are the chances of the package before" begin
    (h, J, mu) = (0.3, 1.7, 0.4)
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = h, conformity = J, hold = mu, pricesensitive = 0.0))
    for b in -4:4
        exponents = [h * a + J * (b / 4) * a - mu * abs(a) for a in -1:1]
        weights = exp.(exponents .- maximum(exponents))
        total = weights[1] + weights[2] + weights[3]
        @test mix.chances[2, b + 5, :] == weights ./ total            # bit for bit
    end
end
