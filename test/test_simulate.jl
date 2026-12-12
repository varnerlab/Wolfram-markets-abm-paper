@testset "a seed repeats a run" begin
    first = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    second = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    other = simulate(smallmarket(exitrule = ExitWhenEmpty(), seed = 2), 400)
    @test first.record == second.record && first.leavers == second.leavers && first.colorcounts == second.colorcounts
    @test first.record.price != other.record.price
end

@testset "records" begin
    run = simulate(smallmarket(), 300; snapshots = [1, 150, 300, 999])
    @test size(run.record, 1) == 300 && run.record.step == collect(1:300)
    @test size(run.colorcounts) == (300, 5)
    @test [s.step for s in run.snapshots] == [1, 150, 300]                 # step 999 is outside the run
    @test length(run.snapshots[2].colors) == 1024 && all(==(150), run.snapshots[2].age)
    @test all(0 .<= run.record.buyshare .<= 1) && all(0 .<= run.record.canbuy .<= 1)
    market = smallmarket()
    simulate(market, 100)
    more = simulate(market, 50)
    @test more.record.step == collect(101:150)                              # the run continues
end

@testset "a panic run matches its control before the panic" begin
    graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 1024, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    group = mostfollowed(graph, 10)
    quiet = simulate(smallmarket(), 400)
    panic = simulate(smallmarket(), 400; panicgroup = group, panicsteps = 201:250)
    @test nopanicsocial(quiet.record)[1:200, :] == nopanicsocial(panic.record)[1:200, :]   # panicsocial counts the group in every step
    @test sum(panic.record.sellshare[201:250]) > sum(quiet.record.sellshare[201:250])
    @test nopanicsocial(simulate(smallmarket(), 400; panicgroup = group, panicsteps = 900:950).record) == nopanicsocial(quiet.record)   # panic steps outside the run
end

@testset "entry mix" begin
    market = smallmarket(exitrule = RandomTurnover(0.01), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    before = simulate(market, 300)
    setentrymix!(market, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = -1.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
    after = simulate(market, 600)
    @test after.record.meansignal[end] < before.record.meansignal[end] - 0.2   # the mean signal of the market falls
    @test after.record.price[end] < before.record.price[end]
    @test traderpolicy(market, 1).rules[0] == market.rules[1, 2]
end

@testset "all or no price-sensitive traders" begin
    for q in (0.0, 1.0)
        run = simulate(smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = q)), 100)
        @test all(==(round(Int64, q * 1024)), run.record.pricesensitive)
        @test !any(isnan, run.record.meansignal) && !any(isnan, run.record.buyshare)   # a market with no social traders reports 0.0
    end
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.0))
    run = simulate(market, 10; panicgroup = [1, 2, 3], panicsteps = 5:10)
    @test all(==(-1), market.lastorders[1:3])                               # panicking price-sensitive traders intend to sell
    @test run.record.sells[5] >= 3                                          # and place Sell orders
end

@testset "the shares count the players who leave in the step" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 0.0
    market.holdings[1:10] .= 1
    run = simulate(market, 1; panicgroup = collect(1:10), panicsteps = 1:1)   # the ten panicking players sell their last share and leave
    @test run.record.sells[1] == 10 && run.record.left[1] == 10
    @test run.record.sellshare[1] == 10 / 1024 && run.record.buyshare[1] == 0.0
    @test run.colorcounts[1, 1] == 10 && sum(run.colorcounts[1, :]) == 1024
end

@testset "a continued run equals one run" begin
    m1 = smallmarket(exitrule = ExitWhenEmpty())
    m2 = smallmarket(exitrule = ExitWhenEmpty())
    a = simulate(m1, 100)
    b = simulate(m1, 50)
    c = simulate(m2, 150)
    @test vcat(a.record, b.record) == c.record
    @test vcat(a.colorcounts, b.colorcounts) == c.colorcounts
    @test vcat(a.leavers, b.leavers) == c.leavers
end

@testset "an empty panic group changes nothing" begin
    @test simulate(smallmarket(), 400; panicgroup = Int64[], panicsteps = 201:250).record == simulate(smallmarket(), 400).record
end

@testset "an entry mix with another number of colors" begin
    market = smallmarket()
    @test_throws ArgumentError setentrymix!(market, build(MyEntryMixModel, (colors = 7, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
end

@testset "step! keeps the step count" begin
    market = smallmarket(exitrule = ExitWhenEmpty())
    simulate(market, 5)
    step!(market, 6)
    step!(market, 7)
    step!(market, 8)
    @test market.steps == 8
    more = simulate(market, 2)
    @test more.record.step == [9, 10] && market.steps == 10
end

@testset "the leavers table can be turned off" begin
    on = simulate(smallmarket(exitrule = ExitWhenEmpty()), 300)
    off = simulate(smallmarket(exitrule = ExitWhenEmpty()), 300; leavers = false)
    @test off.record == on.record && off.colorcounts == on.colorcounts
    @test sum(off.record.left) > 0 && size(on.leavers, 1) == sum(on.record.left)   # the column left still counts the leavers
    @test size(off.leavers) == (0, 10) && names(off.leavers) == names(on.leavers)
    @test eltype.(eachcol(off.leavers)) == [Int64, Int64, Int64, Bool, Float64, Float64, Float64, Float64, Float64, Int64]
    @test eltype.(eachcol(on.leavers)) == eltype.(eachcol(off.leavers))
end

@testset "the keywords take any vector of seats or steps" begin
    vectors = simulate(smallmarket(), 20; panicgroup = collect(1:10), panicsteps = [3, 4, 5], snapshots = [5, 10, 15, 20])
    ranges = simulate(smallmarket(), 20; panicgroup = 1:10, panicsteps = 3:5, snapshots = 5:5:20)
    @test ranges.record == vectors.record && [s.step for s in ranges.snapshots] == [5, 10, 15, 20]
    @test [s.step for s in simulate(smallmarket(), 20; snapshots = 10:10:16000).snapshots] == [10, 20]
    @test simulate(smallmarket(), 20; panicgroup = [7], panicsteps = [3]).record == simulate(smallmarket(), 20; panicgroup = [7], panicsteps = 3:3).record
    @test simulate(smallmarket(), 20; panicgroup = 1:10, panicsteps = 3:2:9).record == simulate(smallmarket(), 20; panicgroup = 1:10, panicsteps = [3, 5, 7, 9]).record
    @test_throws ArgumentError simulate(smallmarket(), 5; panicgroup = 0:3, panicsteps = 1:5)
    @test_throws ArgumentError simulate(smallmarket(), 5; panicgroup = [1025], panicsteps = 1:5)
end

@testset "the number of social players in the panic group" begin
    run = simulate(smallmarket(), 10)
    @test names(run.record) == ["step", "price", "buyshare", "sellshare", "buys", "sells", "matched", "dealer", "filled", "canceled", "rejected",
        "buyqueue", "sellqueue", "left", "canbuy", "cansell", "pricesensitive", "panicsocial", "meansignal", "meanslope", "meanholdshare"]
    @test eltype(run.record.panicsocial) == Int64 && all(==(0), run.record.panicsocial)   # no panic group
    group = [3, 3, 7, 12, 40, 41, 42, 99]                                     # seat 3 twice: the group holds 7 seats
    seats = unique(group)
    panic = falses(1024)
    panic[seats] .= true
    market = smallmarket(exitrule = RandomTurnover(0.05))
    twin = smallmarket(exitrule = RandomTurnover(0.05))
    run = simulate(market, 200; panicgroup = group, panicsteps = 101:150)
    expected = zeros(Int64, 200)
    for t in 1:200
        expected[t] = count(i -> !twin.pricesensitive[i], seats)             # the players seated at the end of step t - 1
        step!(twin, t; panic = (t in 101:150) ? panic : nothing)
    end
    @test run.record.panicsocial == expected
    @test length(unique(expected)) > 1                                        # players leave, so the count changes
    @test all(run.colorcounts[101:150, 1] .>= expected[101:150])            # every social player of the group is at the Sell end
end

@testset "the record against an independent count" begin
    K = 2
    near(a, b) = isapprox(a, b; atol = 1e-12)                                 # a trait mean can be 0, up to the rounding of a sum
    group = [3, 7, 12, 40]
    panic = falses(1024)
    panic[group] .= true
    for exitrule in (ExitWhenEmpty(), RandomTurnover(0.02))
        market = smallmarket(exitrule = exitrule, kind = RandomSocialGraph())
        twin = smallmarket(exitrule = exitrule, kind = RandomSocialGraph())   # stepped part by part, and counted by hand
        run = simulate(market, 300; panicgroup = group, panicsteps = 101:150)
        wrong = Dict("buyshare" => 0, "sellshare" => 0, "colorcounts" => 0, "panicsocial" => 0, "canbuy" => 0, "cansell" => 0,
            "pricesensitive" => 0, "traits" => 0)
        for t in 1:300

            # the players during the step are the players seated at the end of step t - 1 -
            social = .!twin.pricesensitive
            panicsocial = count(social[group])
            stepgroup = (t in 101:150) ? panic : nothing
            orders = zeros(Int64, 1024)
            SocialGraphMarkets._updatesocial!(twin, orders, stepgroup)
            SocialGraphMarkets._updatepricesensitive!(twin, orders, stepgroup)
            buyshare = count(orders[social] .== 1) / count(social)
            sellshare = count(orders[social] .== -1) / count(social)
            colorrow = [count(==(s), twin.colors[social]) for s in -K:K]

            # the rest of the step: orders, fills, leaving, and entering -
            SocialGraphMarkets._placeorders!(twin, orders, t)
            SocialGraphMarkets._cancelorders!(twin, t)
            SocialGraphMarkets._matchorders!(twin)
            SocialGraphMarkets._dealerfill!(twin)
            twin.lastorders = orders
            leaving = falses(1024)
            SocialGraphMarkets._leavers!(twin.exitrule, twin, t, leaving)
            for i in 1:1024
                if leaving[i]
                    SocialGraphMarkets._enter!(twin, i, t)
                end
            end
            SocialGraphMarkets._dropseatorders!(twin.buyqueue, leaving)
            SocialGraphMarkets._dropseatorders!(twin.sellqueue, leaving)

            # the market at the end of the step, after new players are seated -
            price = dealerprice(twin.dealer)
            seated = .!twin.pricesensitive
            meansignal = [sum(ruletraits(r, 9, 1).meansignal for r in twin.rules[i, :]) / 3 for i in 1:1024 if seated[i]]
            slope = [sum(ruletraits(r, 9, 1).slope for r in twin.rules[i, :]) / 3 for i in 1:1024 if seated[i]]
            holdshare = [sum(ruletraits(r, 9, 1).holdshare for r in twin.rules[i, :]) / 3 for i in 1:1024 if seated[i]]

            row = run.record[t, :]
            wrong["buyshare"] += row.buyshare != buyshare
            wrong["sellshare"] += row.sellshare != sellshare
            wrong["colorcounts"] += run.colorcounts[t, :] != colorrow
            wrong["panicsocial"] += row.panicsocial != panicsocial
            wrong["canbuy"] += row.canbuy != count(twin.cash .>= price) / 1024
            wrong["cansell"] += row.cansell != count(twin.holdings .>= 1) / 1024
            wrong["pricesensitive"] += row.pricesensitive != count(twin.pricesensitive)
            wrong["traits"] += !(near(row.meansignal, sum(meansignal) / length(meansignal)) && near(row.meanslope, sum(slope) / length(slope)) &&
                near(row.meanholdshare, sum(holdshare) / length(holdshare)))
        end
        @test all(==(0), values(wrong))
        @test sum(run.record.left) > 0 && twin.cash == market.cash && twin.rules == market.rules   # the twin ran the same market
    end
end

@testset "the trait means are the traits of the players now in the seats" begin

    # the same sums as the record, in seat order, from the rule numbers in a snapshot of the seats -
    function meansfromrules(rules, pricesensitive, bins, maxstep)
        (social, meansignal, slope, holdshare) = (0, 0.0, 0.0, 0.0)
        for i in 1:size(rules, 1)
            if (pricesensitive[i] == false)
                (a, b, c) = (0.0, 0.0, 0.0)
                for r in rules[i, :]
                    traits = ruletraits(r, bins, maxstep)
                    (a, b, c) = (a + traits.meansignal, b + traits.slope, c + traits.holdshare)
                end
                number = size(rules, 2)
                (social, meansignal, slope, holdshare) = (social + 1, meansignal + a / number, slope + b / number, holdshare + c / number)
            end
        end
        return (meansignal / social, slope / social, holdshare / social)
    end

    # new players take seats in most steps, and the record equals the sums over the rule numbers at every step, bit for bit -
    for (exitrule, bins, maxstep) in ((RandomTurnover(0.05), 9, 1), (ExitWhenEmpty(), 5, 1), (RandomTurnover(0.05), 5, 2))
        market = smallmarket(N = 400, exitrule = exitrule, bins = bins, maxstep = maxstep)
        first = simulate(market, 60; snapshots = 1:60)
        second = simulate(market, 60; snapshots = 61:120)   # a continued run starts from the players now in the seats
        wrong = 0
        for run in (first, second), (k, snapshot) in enumerate(run.snapshots)
            row = run.record[k, :]
            wrong += (row.meansignal, row.meanslope, row.meanholdshare) != meansfromrules(snapshot.rules, snapshot.pricesensitive, bins, maxstep)
        end
        @test wrong == 0
        @test sum(first.record.left) > 0 && sum(second.record.left) > 0 && length(first.snapshots) == 60 && length(second.snapshots) == 60
    end

    # rule numbers written into the market by hand before a run are the rule numbers the record reports -
    market = smallmarket(N = 400, bins = 5)
    market.rules .= 242                                    # rule 242 buys at every bin
    run = simulate(market, 3)
    @test all(==(1.0), run.record.meansignal) && all(==(0.0), run.record.meanslope) && all(==(0.0), run.record.meanholdshare)
end

@testset "runs, a new entry mix, and policy traits with a largest step above 1" begin

    # the trait means of the social players, from the rule numbers in market.rules, with the same sums in seat order as the record -
    function traitmeansfromrules(market)
        (social, meansignal, slope, holdshare) = (0, 0.0, 0.0, 0.0)
        number = size(market.rules, 2)
        for i in 1:size(market.rules, 1)
            if (market.pricesensitive[i] == false)
                (a, b, c) = (0.0, 0.0, 0.0)
                for r in market.rules[i, :]
                    traits = ruletraits(r, market.number_of_bins, market.maxstep)
                    (a, b, c) = (a + traits.meansignal, b + traits.slope, c + traits.holdshare)
                end
                (social, meansignal, slope, holdshare) = (social + 1, meansignal + a / number, slope + b / number, holdshare + c / number)
            end
        end
        return (meansignal / social, slope / social, holdshare / social)
    end

    # the largest step 3, which is 2K - 1, at five colors, and the largest step 2 at seven colors, where a player at color
    # -1 with the signal 2 lands on the middle color 1. Players leave and enter in each run of 100 steps -
    for (colors, maxstep) in ((5, 3), (7, 2))
        market = smallmarket(N = 400, colors = colors, bins = 5, maxstep = maxstep, exitrule = RandomTurnover(0.05))
        run = simulate(market, 100)
        K = div(colors - 1, 2)                                                       # the colors run from -K to K
        @test sum(run.record.left) > 0                                               # players leave, and new players enter
        @test all(-K .<= market.colors .<= K)                                        # every color is on the ladder
        @test all(0 .<= market.rules .< (2 * maxstep + 1)^5)                         # every rule number is in range for five bins
        last = run.record[end, :]
        @test (last.meansignal, last.meanslope, last.meanholdshare) == traitmeansfromrules(market)   # bit for bit
    end

    # a new entry mix with the largest step 2 of the market and a strong Sell lean: the new players draw rule numbers in
    # range, and the mean signal of the record falls -
    market = smallmarket(N = 400, bins = 5, maxstep = 2, exitrule = RandomTurnover(0.05), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    before = simulate(market, 100)
    setentrymix!(market, build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 2, lean = -3.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
    after = simulate(market, 200)
    entered = [i for i in 1:400 if market.born[i] > 100]                             # the players who entered after the change
    @test length(entered) > 0 && all(0 .<= market.rules[entered, :] .< 5^5)
    @test after.record.meansignal[end] < before.record.meansignal[end] - 0.5

    # a policy drawn from an entry mix with the largest step 2 has the largest step 2, and a policy whose three base
    # rules are rule 2930, [-2, -1, 0, 1, 2], has the traits of rule 2930 -
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    drawn = drawpolicy(Xoshiro(3), mix)
    @test drawn.maxstep == 2 && drawn.bins == 5 && all(r -> 0 <= r < 5^5, values(drawn.rules))
    traits = policytraits(build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 2930, 0 => 2930, 1 => 2930))))
    @test traits.meansignal == 0.0 && traits.slope == 1.0 && traits.holdshare ≈ 0.2 && traits.rest == 0.0
end
