# ------------------------------------------------------------------------------------------------ #
# test_pilots.jl
#
# Tests the pilot scripts: the cases of each pilot, a smoke run of its first 8 cases at 16 x 16
# traders and 100 steps per phase, and the arithmetic of its verdict table on a made-up summary.
# Included by `studies/test/runtests.jl`.
# ------------------------------------------------------------------------------------------------ #

include(joinpath(@__DIR__, "..", "pilots", "pilot1-social-effect.jl"))

@testset "pilot1" begin

    # the 144 cases, each with its own name
    cases = pilot1cases()
    @test length(cases) == 144
    casenames = [case.name for case in cases]
    @test length(unique(casenames)) == 144

    # the first case: block A, exit empty, J = 0, h = -0.5, preferential graph, replicate 1
    c1 = cases[1]
    @test c1.name == "A-empty-J0-h-0.5-preferential-r1"
    @test c1.settings.side == 256 && c1.settings.exit == "empty" && c1.settings.conformity == 0.0
    @test c1.settings.kind == "preferential" && c1.settings.seed == 1 && c1.settings.graphseed == 1
    @test length(c1.phases) == 2
    @test keys(c1.phases[1]) == (:steps,) && c1.phases[1].steps == 10000
    @test keys(c1.phases[2]) == (:steps, :lean) && c1.phases[2].steps == 10000 && c1.phases[2].lean == -0.5
    @test c1.snapshots == [10000, 20000]
    @test c1.factors == (block = "A", lever = "base", exit = "empty", J = 0.0, h = -0.5, kind = "preferential", r = 1)

    # 48 cases in block A and 96 in block B, and the factors agree with the settings
    blocks = [case.factors.block for case in cases]
    @test count(==("A"), blocks) == 48
    @test count(==("B"), blocks) == 96
    @test all([case.settings.conformity == case.factors.J for case in cases])
    @test all([case.settings.exit == case.factors.exit && case.settings.kind == case.factors.kind for case in cases])
    @test all([case.settings.seed == case.factors.r && case.settings.graphseed == case.factors.r for case in cases])
    @test all([case.phases[2].lean == case.factors.h for case in cases])
    @test all([case.settings.exit == "empty" for case in cases if case.factors.block == "B"])
    @test cases[25].name == "A-turnover-J0-h-0.5-preferential-r1" && cases[25].settings.turnover == 0.001
    @test cases[49].name == "B-mu-1-J0-h-0.5-preferential-r1"

    # each lever of block B changes its own setting, and only that setting
    base = baselinesettings()
    for case in cases
        s = case.settings
        lever = case.factors.lever
        if (lever == "mu-1" || lever == "mu1")
            @test s.hold == parse(Float64, lever[3:end]) && s.news == base.news && s.cash == base.cash
        elseif (lever == "nu0.05" || lever == "nu0.2")
            @test s.news == parse(Float64, lever[3:end]) && s.hold == base.hold && s.cash == base.cash
        elseif (lever == "budget300x3")
            @test s.cash == 300.0 && s.holdings == 3 && s.hold == base.hold && s.news == base.news
        elseif (lever == "budget10000x100")
            @test s.cash == 10000.0 && s.holdings == 100 && s.hold == base.hold && s.news == base.news
        else
            @test lever == "base" && s.hold == base.hold && s.news == base.news && s.cash == base.cash
        end
    end

    # the small cases divide every number of steps by shrink, and shrink must be at least 1
    small = pilot1cases(; side = 16, shrink = 100)
    @test all([phase.steps == 100 for case in small for phase in case.phases])
    @test all([case.snapshots == [100, 200] && case.settings.side == 16 for case in small])
    @test [case.name for case in small] == casenames
    @test_throws ArgumentError pilot1cases(; shrink = 0)

    # the smoke run: the first 8 cases, at 16 x 16 traders and 100 steps per phase, as main() runs them
    folder = mktempdir()
    @test runcases(small[1:8], folder; binevery = 100) == 8
    table = pilot1summary(folder, small[1:8])
    @test nrow(table) == 8
    for column in ["block", "lever", "exit", "J", "h", "kind", "r", "pricebefore", "priceend", "logchange", "extreme",
        "halfstep", "activitybefore", "activityend", "nonzerobefore", "nonzeroend", "slopebefore", "holdsharebefore",
        "meansignalend", "leftbefore", "leftafter", "canbuybefore", "cansellbefore"]
        @test column in names(table)
    end
    @test table.name == casenames[1:8]
    @test all(table.pricebefore .> 0.0) && all(table.priceend .> 0.0)
    @test all(table.logchange .≈ log.(table.priceend ./ table.pricebefore))
    @test all(0.0 .<= table.nonzerobefore .<= 1.0) && all(0.0 .<= table.nonzeroend .<= 1.0)

    # the summary reads the record and the bins of the first case at the windows of its phases
    loaded = loadcase(joinpath(folder, small[1].name))
    @test table.pricebefore[1] == median(loaded.record.price[91:100])
    @test table.priceend[1] == median(loaded.record.price[191:200])
    @test table.extreme[1] == minimum(loaded.record.price[101:200])
    @test small[5].factors.h == 0.5
    @test table.extreme[5] == maximum(loadcase(joinpath(folder, small[5].name)).record.price[101:200])
    @test table.leftbefore[1] + table.leftafter[1] == sum(loaded.record.left)
    @test table.nonzerobefore[1] == loaded.bins.nonzero[loaded.bins.step .== 100][1]
    @test isequal(table.halfstep[1], halfreturnstep(loaded.record.price, table.priceend[1], 100))
    @test table.canbuybefore[1] ≈ mean(loaded.record.canbuy[91:100])
    @test table.cansellbefore[1] ≈ mean(loaded.record.cansell[91:100])

    # a saved case built by hand, with phases of 100 steps and the lean h = -0.5 in phase 2; the values
    # differ between the two phases and between the last tenth of a phase and the steps before it
    hand = small[1]
    price = fill(150.0, 200)
    price[50] = 30.0                                  # a low price in phase 1, outside phase 2
    price[91:100] = collect(96.0:105.0)               # the last tenth of phase 1: median 100.5
    for k in 101:190
        price[k] = 120.0 - 0.5 * (k - 100)            # phase 2 falls from 119.5 to 75.0
    end
    price[150] = 40.0                                 # the lowest price of phase 2
    price[191:200] = collect(60.0:69.0)               # the last tenth of phase 2: median 64.5
    buyshare = fill(0.5, 200)
    buyshare[91:100] = collect(0.01:0.01:0.10)        # mean 0.055
    buyshare[191:200] .= 0.04
    sellshare = fill(0.3, 200)
    sellshare[91:100] .= 0.02
    sellshare[191:200] = collect(0.01:0.01:0.10)      # mean 0.055
    left = vcat(fill(1, 100), fill(2, 100))
    canbuy = fill(0.1, 200)
    canbuy[91:95] .= 0.8
    canbuy[96:100] .= 0.6                             # mean 0.7 over the last tenth, 0.6 at step 100
    cansell = fill(0.2, 200)
    cansell[91:99] .= 0.9
    cansell[100] = 0.0                                # mean 0.81 over the last tenth, 0.0 at step 100
    meanslope = 0.001 .* collect(1.0:200.0)
    meanholdshare = 0.3 .+ 0.0001 .* collect(1.0:200.0)
    meansignal = -0.001 .* collect(1.0:200.0)
    record = DataFrame(step = collect(1:200), price = price, buyshare = buyshare, sellshare = sellshare,
        buys = zeros(Int64, 200), sells = zeros(Int64, 200), matched = zeros(Int64, 200), dealer = zeros(Int64, 200),
        filled = zeros(Int64, 200), canceled = zeros(Int64, 200), rejected = zeros(Int64, 200),
        buyqueue = zeros(Int64, 200), sellqueue = zeros(Int64, 200), left = left, canbuy = canbuy, cansell = cansell,
        pricesensitive = zeros(Int64, 200), panicsocial = zeros(Int64, 200), meansignal = meansignal,
        meanslope = meanslope, meanholdshare = meanholdshare)
    nonzero = [0.9, 0.2, 0.4, 0.8, 0.05]              # rows at steps 50, 95, 100, 150, and 200
    bins = DataFrame(step = [50, 95, 100, 150, 200], sell4 = zeros(5), sell3 = zeros(5), sell2 = zeros(5),
        sell1 = zeros(5), zero = 1.0 .- nonzero, buy1 = nonzero, buy2 = zeros(5), buy3 = zeros(5), buy4 = zeros(5),
        nonzero = nonzero)
    leavers = DataFrame(step = Int64[], seat = Int64[], age = Int64[], pricesensitive = Bool[], meansignal = Float64[],
        slope = Float64[], holdshare = Float64[], rest = Float64[], cash = Float64[], holdings = Int64[])
    result = (record = record, colorcounts = zeros(Int64, 200, 5), snapshots = NamedTuple[], leavers = leavers,
        bins = bins)
    handfolder = mktempdir()
    savecase(joinpath(handfolder, hand.name), hand, result, "handmade")
    row = pilot1summary(handfolder, [hand])[1, :]
    @test row.pricebefore == 100.5
    @test row.priceend == 64.5
    @test row.logchange ≈ log(64.5 / 100.5)
    @test row.extreme == 40.0
    @test row.halfstep == 71                          # step 171, price 84.5, within 20.25 of 64.5
    @test row.activitybefore ≈ 0.075
    @test row.activityend ≈ 0.095
    @test row.nonzerobefore ≈ 0.3
    @test row.nonzeroend ≈ 0.05
    @test row.slopebefore ≈ 0.1
    @test row.holdsharebefore ≈ 0.31
    @test row.meansignalend ≈ -0.2
    @test row.leftbefore == 100
    @test row.leftafter == 200
    @test row.canbuybefore ≈ 0.7
    @test row.cansellbefore ≈ 0.81

    # a summary of a case whose saved run has other settings stops with an error
    changed = merge(hand, (settings = merge(hand.settings, (conformity = 2.0,)),))
    @test_throws ArgumentError pilot1summary(handfolder, [changed])

    # the verdict of the smoke run: every case has J = 0, so the table has no row
    verdict = pilot1verdict(table)
    @test verdict isa DataFrame
    @test nrow(verdict) == 0
    for column in ["block", "lever", "exit", "h", "kind", "J", "effect", "effectlow", "effecthigh", "social",
        "nonzerobefore0", "nonzerobeforeJ", "activitybefore0", "activitybeforeJ"]
        @test column in names(verdict)
    end

    # the plots of the smoke run: the price and the nonzero share for each graph and each lean h
    paths = pilot1plots(folder, table)
    @test length(paths) == 8
    @test all(isfile.(paths))
    @test all(endswith.(paths, ".png"))

    # the verdict arithmetic on a made-up summary
    made = DataFrame(block = String[], lever = String[], exit = String[], J = Float64[], h = Float64[], kind = String[],
        r = Int64[], logchange = Float64[], nonzerobefore = Float64[], activitybefore = Float64[])

    # block A, exit empty: both replicates lower the log change by at least 0.2
    push!(made, ("A", "base", "empty", 0.0, -0.5, "preferential", 1, -1.0, 0.1, 0.02))
    push!(made, ("A", "base", "empty", 0.0, -0.5, "preferential", 2, -1.25, 0.2, 0.04))
    push!(made, ("A", "base", "empty", 2.0, -0.5, "preferential", 1, -1.5, 0.3, 0.06))
    push!(made, ("A", "base", "empty", 2.0, -0.5, "preferential", 2, -1.5, 0.5, 0.08))

    # block A, exit turnover: opposite signs at J = 2, and one small effect at J = 4
    push!(made, ("A", "base", "turnover", 0.0, 0.5, "grid", 1, 0.5, 0.1, 0.02))
    push!(made, ("A", "base", "turnover", 0.0, 0.5, "grid", 2, 0.25, 0.1, 0.02))
    push!(made, ("A", "base", "turnover", 2.0, 0.5, "grid", 1, 1.0, 0.2, 0.03))
    push!(made, ("A", "base", "turnover", 2.0, 0.5, "grid", 2, 0.0, 0.2, 0.03))
    push!(made, ("A", "base", "turnover", 4.0, 0.5, "grid", 1, 0.75, 0.4, 0.05))
    push!(made, ("A", "base", "turnover", 4.0, 0.5, "grid", 2, 0.375, 0.4, 0.05))

    # block B: replicate 2 at J = 0 is absent
    push!(made, ("B", "mu1", "empty", 0.0, -0.5, "grid", 1, -0.5, 0.1, 0.01))
    push!(made, ("B", "mu1", "empty", 2.0, -0.5, "grid", 1, -1.0, 0.2, 0.02))
    push!(made, ("B", "mu1", "empty", 2.0, -0.5, "grid", 2, -1.0, 0.4, 0.04))

    v = pilot1verdict(made)
    @test nrow(v) == 4
    @test v.J == [2.0, 2.0, 4.0, 2.0]

    # the effects -0.5 and -0.25: mean -0.375, same sign, both at least 0.2 in size
    @test v.effect[1] ≈ -0.375 && v.effectlow[1] ≈ -0.5 && v.effecthigh[1] ≈ -0.25
    @test v.social[1] === true
    @test v.nonzerobefore0[1] ≈ 0.15 && v.nonzerobeforeJ[1] ≈ 0.4
    @test v.activitybefore0[1] ≈ 0.03 && v.activitybeforeJ[1] ≈ 0.07

    # the effects 0.5 and -0.25: opposite signs
    @test v.effect[2] ≈ 0.125 && v.effectlow[2] ≈ -0.25 && v.effecthigh[2] ≈ 0.5
    @test v.social[2] === false

    # the effects 0.25 and 0.125: the same sign, but one is smaller than 0.2
    @test v.effect[3] ≈ 0.1875 && v.effectlow[3] ≈ 0.125 && v.effecthigh[3] ≈ 0.25
    @test v.social[3] === false
    @test v.nonzerobeforeJ[3] ≈ 0.4

    # a replicate at J = 0 is absent: every column that needs it is missing
    @test ismissing(v.effect[4]) && ismissing(v.effectlow[4]) && ismissing(v.effecthigh[4]) && ismissing(v.social[4])
    @test ismissing(v.nonzerobefore0[4]) && ismissing(v.activitybefore0[4])
    @test v.nonzerobeforeJ[4] ≈ 0.3 && v.activitybeforeJ[4] ≈ 0.03

    # the effect plot draws a made-up verdict, and skips a verdict with no effect
    effectpath = joinpath(mktempdir(), "pilot1-effect-nonzero.png")
    @test pilot1effectplot(v, effectpath) == true && isfile(effectpath)
    @test pilot1effectplot(verdict, joinpath(mktempdir(), "none.png")) == false

    # two rows with the same factors are rejected
    @test_throws ArgumentError pilot1verdict(vcat(made, made[1:1, :]))
end

include(joinpath(@__DIR__, "..", "pilots", "pilot2-return-level.jl"))

@testset "pilot2" begin

    # the 144 cases, each with its own name, 24 for each budget, in the order of the budgets
    cases = pilot2cases()
    @test length(cases) == 144
    casenames = [case.name for case in cases]
    @test length(unique(casenames)) == 144
    budgetlabels = [case.factors.budget for case in cases]
    @test unique(budgetlabels) == ["base", "c2000", "c500", "c2000s20", "new2000", "new500"]
    for label in ["base", "c2000", "c500", "c2000s20", "new2000", "new500"]
        @test count(==(label), budgetlabels) == 24
    end

    # the first case: budget base, h = -0.5, q = 20/225, preferential graph, replicate 1, the baseline settings
    c1 = cases[1]
    @test c1.name == "base-h-0.5-q20-preferential-r1"
    @test c1.settings == baselinesettings()
    @test c1.settings.side == 256 && c1.settings.exit == "empty" && c1.settings.conformity == 0.0
    @test c1.settings.price == 100.0 && c1.settings.pricesensitive == 20 / 225
    @test c1.settings.cash == 1000.0 && c1.settings.holdings == 10
    @test c1.settings.kind == "preferential" && c1.settings.seed == 1 && c1.settings.graphseed == 1
    @test length(c1.phases) == 3
    @test c1.phases[1] == (steps = 5000,)
    @test c1.phases[2] == (steps = 2000, lean = -0.5)
    @test c1.phases[3] == (steps = 18000, lean = 0.0)
    @test c1.snapshots == [5000, 7000, 25000]
    @test c1.factors == (budget = "base", h = -0.5, q = 20 / 225, kind = "preferential", r = 1, target = 100.0)

    # the order of the cases: budget, then h, then q, then the graph, then the replicate
    @test cases[2].name == "base-h-0.5-q20-preferential-r2"
    @test cases[3].name == "base-h-0.5-q20-grid-r1"
    @test cases[5].name == "base-h-0.5-q0-preferential-r1"
    @test cases[9].name == "base-h0-q20-preferential-r1"
    @test cases[17].name == "base-h0.5-q20-preferential-r1"
    @test cases[25].name == "c2000-h-0.5-q20-preferential-r1"
    @test cases[121].name == "new500-h-0.5-q20-preferential-r1"

    # every case: the factors agree with the settings and the phases, and phase 3 ends the lean
    @test all([case.settings.exit == "empty" && case.settings.conformity == 0.0 for case in cases])
    @test all([case.settings.price == 100.0 for case in cases])
    @test all([case.settings.pricesensitive == case.factors.q for case in cases])
    @test all([case.settings.kind == case.factors.kind for case in cases])
    @test all([case.settings.seed == case.factors.r && case.settings.graphseed == case.factors.r for case in cases])
    @test all([case.phases[2].lean == case.factors.h for case in cases])
    @test all([case.phases[3] == (steps = 18000, lean = 0.0) for case in cases])
    @test all([case.phases[1] == (steps = 5000,) for case in cases])
    @test sort(unique([case.factors.q for case in cases])) == [0.0, 20 / 225]

    # each budget: the cash and shares of the starting players, the budget of phase 2, and the target
    for case in cases
        s = case.settings
        label = case.factors.budget
        target = case.factors.target
        if (label == "base")
            @test s.cash == 1000.0 && s.holdings == 10 && keys(case.phases[2]) == (:steps, :lean) && target == 100.0
        elseif (label == "c2000")
            @test s.cash == 2000.0 && s.holdings == 10 && keys(case.phases[2]) == (:steps, :lean) && target == 200.0
        elseif (label == "c500")
            @test s.cash == 500.0 && s.holdings == 10 && keys(case.phases[2]) == (:steps, :lean) && target == 50.0
        elseif (label == "c2000s20")
            @test s.cash == 2000.0 && s.holdings == 20 && keys(case.phases[2]) == (:steps, :lean) && target == 100.0
        elseif (label == "new2000")
            @test s.cash == 1000.0 && s.holdings == 10 && target == 200.0
            @test keys(case.phases[2]) == (:steps, :lean, :cash, :holdings)
            @test case.phases[2].cash == 2000.0 && case.phases[2].holdings == 10
        else
            @test label == "new500" && s.cash == 1000.0 && s.holdings == 10 && target == 50.0
            @test keys(case.phases[2]) == (:steps, :lean, :cash, :holdings)
            @test case.phases[2].cash == 500.0 && case.phases[2].holdings == 10
        end
    end

    # a new2000 case and a c2000s20 case, read in full
    new2000 = cases[findfirst(==("new2000-h0.5-q0-grid-r2"), casenames)]
    @test new2000.settings.cash == 1000.0 && new2000.settings.holdings == 10
    @test new2000.phases[2] == (steps = 2000, lean = 0.5, cash = 2000.0, holdings = 10)
    @test new2000.phases[3] == (steps = 18000, lean = 0.0)
    @test new2000.settings.pricesensitive == 0.0 && new2000.settings.kind == "grid" && new2000.settings.seed == 2
    s20 = cases[findfirst(==("c2000s20-h0-q20-preferential-r1"), casenames)]
    @test s20.settings.cash == 2000.0 && s20.settings.holdings == 20
    @test s20.phases == [(steps = 5000,), (steps = 2000, lean = 0.0), (steps = 18000, lean = 0.0)]

    # the small cases divide every number of steps and every snapshot step by shrink
    small = pilot2cases(; side = 16, shrink = 100)
    @test all([[phase.steps for phase in case.phases] == [50, 20, 180] for case in small])
    @test all([case.snapshots == [50, 70, 250] && case.settings.side == 16 for case in small])
    @test [case.name for case in small] == casenames
    @test_throws ArgumentError pilot2cases(; shrink = 0)
    @test_throws ArgumentError pilot2cases(; shrink = 2001)

    # the smoke run: the first 8 cases, at 16 x 16 traders and phases of 50, 20, and 180 steps, as main() runs them
    folder = mktempdir()
    @test runcases(small[1:8], folder; binevery = 100) == 8
    table = pilot2summary(folder, small[1:8])
    @test nrow(table) == 8
    for column in ["name", "budget", "h", "q", "kind", "r", "target", "levelbefore", "priceeventend", "extreme",
        "extremestep", "levelend", "ratio", "halfreturn", "drift", "leftevent", "leftafter", "pricesensitiveend",
        "pricemax", "pricemin"]
        @test column in names(table)
    end
    @test table.name == casenames[1:8]
    @test all(table.levelbefore .> 0.0) && all(table.levelend .> 0.0) && all(table.pricemin .> 0.0)
    @test all(table.ratio .≈ table.levelend ./ table.target)
    @test all(table.drift .≈ log.(table.levelend ./ table.levelbefore))
    @test all(51 .<= table.extremestep .<= 250)

    # the summary reads the record of the first case at the windows of its phases
    loaded = loadcase(joinpath(folder, small[1].name))
    price = loaded.record.price
    @test table.levelbefore[1] == median(price[41:50])
    @test table.priceeventend[1] == price[70]
    @test table.levelend[1] == median(price[233:250])
    @test table.extreme[1] == price[table.extremestep[1]]
    @test abs(table.extreme[1] - table.levelbefore[1]) == maximum(abs.(price[51:250] .- table.levelbefore[1]))
    @test table.leftevent[1] == sum(loaded.record.left[51:70])
    @test table.leftafter[1] == sum(loaded.record.left[71:250])
    @test table.pricesensitiveend[1] == loaded.record.pricesensitive[250]
    @test table.pricemax[1] == maximum(price) && table.pricemin[1] == minimum(price)

    # the columns of the excursion during the lean and of the trend at the end, read against the same record
    for column in ["eventmove", "eventextreme", "eventextremestep", "levelprev", "trendend"]
        @test column in names(table)
    end
    @test table.eventmove[1] ≈ log(price[70] / table.levelbefore[1])
    @test 51 <= table.eventextremestep[1] <= 70
    @test table.eventextreme[1] == price[table.eventextremestep[1]]
    @test abs(table.eventextreme[1] - table.levelbefore[1]) == maximum(abs.(price[51:70] .- table.levelbefore[1]))
    @test table.levelprev[1] == median(price[215:232])
    @test table.trendend[1] ≈ log(table.levelend[1] / table.levelprev[1])

    # a saved case built by hand, with phases of 50, 20, and 180 steps (ends 50, 70, 250); the values
    # differ between the phases, and between each window and the steps next to it
    hand = small[1]
    price = fill(100.0, 250)
    price[10] = 5.0                                   # the lowest price of the run, in phase 1
    price[20] = 190.0                                 # the highest price of the run, in phase 1
    price[41:50] = collect(91.0:100.0)                # the last fifth of phase 1: median 95.5; last tenth 98.0
    for k in 51:70
        price[k] = 95.5 - 2.0 * (k - 50)              # phase 2 falls from 93.5 to 55.5
    end
    price[60] = 15.0                                  # 80.5 from 95.5, but 85.0 from 100.0
    for k in 71:130
        price[k] = 55.5 + 0.5 * (k - 70)              # phase 3 rises from 56.0 to 85.5
    end
    price[131:204] .= 85.0
    for k in 205:232
        price[k] = 60.0 + (k - 205)                   # 60.0 to 87.0; steps 215 to 232 hold 70.0 to 87.0, median 78.5
    end
    price[200] = 177.0                                # 81.5 from 95.5, the farthest after step 50
    price[233:250] = collect(81.0:98.0)               # the last tenth of phase 3: median 89.5
    left = vcat(fill(1, 50), fill(2, 20), fill(3, 180))
    sensitive = 3 .* collect(1:250)
    record = DataFrame(step = collect(1:250), price = price, buyshare = fill(0.1, 250), sellshare = fill(0.1, 250),
        buys = zeros(Int64, 250), sells = zeros(Int64, 250), matched = zeros(Int64, 250), dealer = zeros(Int64, 250),
        filled = zeros(Int64, 250), canceled = zeros(Int64, 250), rejected = zeros(Int64, 250),
        buyqueue = zeros(Int64, 250), sellqueue = zeros(Int64, 250), left = left, canbuy = fill(0.5, 250),
        cansell = fill(0.5, 250), pricesensitive = sensitive, panicsocial = zeros(Int64, 250),
        meansignal = zeros(250), meanslope = zeros(250), meanholdshare = fill(1 / 3, 250))
    bins = DataFrame(step = [50, 70, 250], sell4 = zeros(3), sell3 = zeros(3), sell2 = zeros(3), sell1 = zeros(3),
        zero = fill(0.5, 3), buy1 = fill(0.5, 3), buy2 = zeros(3), buy3 = zeros(3), buy4 = zeros(3),
        nonzero = fill(0.5, 3))
    leavers = DataFrame(step = Int64[], seat = Int64[], age = Int64[], pricesensitive = Bool[], meansignal = Float64[],
        slope = Float64[], holdshare = Float64[], rest = Float64[], cash = Float64[], holdings = Int64[])
    result = (record = record, colorcounts = zeros(Int64, 250, 5), snapshots = NamedTuple[], leavers = leavers,
        bins = bins)
    handfolder = mktempdir()
    savecase(joinpath(handfolder, hand.name), hand, result, "handmade")
    row = pilot2summary(handfolder, [hand])[1, :]
    @test row.name == "base-h-0.5-q20-preferential-r1"
    @test row.budget == "base" && row.h == -0.5 && row.q == 20 / 225 && row.kind == "preferential" && row.r == 1
    @test row.target == 100.0
    @test row.levelbefore == 95.5
    @test row.priceeventend == 55.5
    @test row.extreme == 177.0
    @test row.extremestep == 200
    @test row.levelend == 89.5
    @test row.ratio ≈ 0.895
    @test row.halfreturn == 34                        # step 104, price 72.5, within 17.0 of 89.5
    @test row.drift ≈ log(89.5 / 95.5)
    @test row.leftevent == 40
    @test row.leftafter == 540
    @test row.pricesensitiveend == 750
    @test row.pricemax == 190.0
    @test row.pricemin == 5.0
    @test row.eventmove ≈ log(55.5 / 95.5)
    @test row.eventextreme == 15.0                    # the farthest from 95.5 over steps 51 to 70 only
    @test row.eventextremestep == 60
    @test row.levelprev == 78.5                       # steps 215 to 232; one step earlier gives 77.5, later 79.5
    @test row.trendend ≈ log(89.5 / 78.5)

    # the same record with the lean h = 0 and a lower price at step 60: no half return, and the extreme in phase 2
    lower = copy(record)
    lower.price[60] = 2.0                             # 93.5 from 95.5, the farthest after step 50
    nolean = small[9]
    @test nolean.factors.h == 0.0
    savecase(joinpath(handfolder, nolean.name), nolean, merge(result, (record = lower,)), "handmade")
    row0 = pilot2summary(handfolder, [nolean])[1, :]
    @test ismissing(row0.halfreturn)
    @test row0.extreme == 2.0 && row0.extremestep == 60
    @test row0.levelbefore == 95.5 && row0.levelend == 89.5 && row0.priceeventend == 55.5
    @test row0.pricemax == 190.0 && row0.pricemin == 2.0
    @test row0.eventextreme == 2.0 && row0.eventextremestep == 60
    @test row0.levelprev == 78.5 && row0.trendend ≈ log(89.5 / 78.5)

    # the record of the first hand-built case under the budget new500: the target is the cash per share of a new
    # player, 500 USD / 10 shares, not the cash per share of a starting player
    new500 = small[121]
    @test new500.factors.budget == "new500" && new500.settings.cash == 1000.0
    savecase(joinpath(handfolder, new500.name), new500, result, "handmade")
    row500 = pilot2summary(handfolder, [new500])[1, :]
    @test row500.target == 50.0
    @test row500.ratio ≈ 1.79
    @test row500.halfreturn == 34

    # a summary of a case whose saved run has other settings stops with an error
    changed = merge(hand, (settings = merge(hand.settings, (cash = 2000.0,)),))
    @test_throws ArgumentError pilot2summary(handfolder, [changed])

    # the verdict of the smoke run: four combinations, each with the Sell lean only
    verdict = pilot2verdict(table)
    @test verdict isa DataFrame
    @test nrow(verdict) == 4
    for column in ["budget", "q", "kind", "target", "levelsell", "levelnone", "levelbuy", "ratiosell", "rationone",
        "ratiobuy", "returns"]
        @test column in names(verdict)
    end
    @test verdict.kind == ["preferential", "grid", "preferential", "grid"]
    @test verdict.q == [20 / 225, 20 / 225, 0.0, 0.0]
    @test verdict.levelsell[1] ≈ (table.levelend[1] + table.levelend[2]) / 2
    @test verdict.ratiosell[1] ≈ verdict.levelsell[1] / 100.0
    @test all(ismissing.(verdict.levelnone)) && all(ismissing.(verdict.levelbuy)) && all(ismissing.(verdict.returns))
    for column in ["movesell", "movebuy", "trendsell", "trendnone", "trendbuy", "settled"]
        @test column in names(verdict)
    end
    @test verdict.movesell[1] ≈ (table.eventmove[1] + table.eventmove[2]) / 2
    @test verdict.trendsell[1] ≈ (table.trendend[1] + table.trendend[2]) / 2
    @test all(ismissing.(verdict.movebuy)) && all(ismissing.(verdict.trendnone)) && all(ismissing.(verdict.settled))

    # the plots of the smoke run: the price plot for each graph and each chance q, and the plot of the level against
    # the target
    paths = pilot2plots(folder, table)
    @test length(paths) == 5
    @test sort(basename.(paths)) == ["pilot2-level-target.png", "pilot2-price-grid-q0.png", "pilot2-price-grid-q20.png",
        "pilot2-price-preferential-q0.png", "pilot2-price-preferential-q20.png"]
    @test all(isfile.(paths))
    @test all(endswith.(paths, ".png"))

    # the verdict arithmetic on a made-up summary
    made = DataFrame(budget = String[], h = Float64[], q = Float64[], kind = String[], r = Int64[],
        target = Float64[], levelend = Float64[], eventmove = Float64[], trendend = Float64[])

    # base, q = 20/225, preferential: ratios 1.0, 0.8, and 1.25, the last two at the ends of the range
    push!(made, ("base", -0.5, 20 / 225, "preferential", 1, 100.0, 90.0, -0.2, 0.005))
    push!(made, ("base", -0.5, 20 / 225, "preferential", 2, 100.0, 110.0, -0.4, -0.005))
    push!(made, ("base", 0.0, 20 / 225, "preferential", 1, 100.0, 80.0, 0.0, 0.01))
    push!(made, ("base", 0.0, 20 / 225, "preferential", 2, 100.0, 80.0, 0.0, 0.01))
    push!(made, ("base", 0.5, 20 / 225, "preferential", 1, 100.0, 120.0, 0.1, -0.01))
    push!(made, ("base", 0.5, 20 / 225, "preferential", 2, 100.0, 130.0, 0.3, -0.01))

    # c2000, q = 0, grid: the Buy lean ends at 1.255 times the target, just above the range
    push!(made, ("c2000", -0.5, 0.0, "grid", 1, 200.0, 150.0, -0.1, 0.0))
    push!(made, ("c2000", -0.5, 0.0, "grid", 2, 200.0, 170.0, -0.1, 0.0))
    push!(made, ("c2000", 0.0, 0.0, "grid", 1, 200.0, 200.0, 0.0, 0.0))
    push!(made, ("c2000", 0.0, 0.0, "grid", 2, 200.0, 220.0, 0.0, 0.0))
    push!(made, ("c2000", 0.5, 0.0, "grid", 1, 200.0, 250.0, 0.5, 0.012))
    push!(made, ("c2000", 0.5, 0.0, "grid", 2, 200.0, 252.0, 0.7, 0.010))

    # c500, q = 20/225, grid: the Sell lean ends at 0.795 times the target, just below the range
    push!(made, ("c500", -0.5, 20 / 225, "grid", 1, 50.0, 39.5, -0.3, -0.002))
    push!(made, ("c500", -0.5, 20 / 225, "grid", 2, 50.0, 40.0, -0.3, 0.002))
    push!(made, ("c500", 0.0, 20 / 225, "grid", 1, 50.0, 50.0, 0.0, 0.0))
    push!(made, ("c500", 0.0, 20 / 225, "grid", 2, 50.0, 50.0, 0.0, 0.0))
    push!(made, ("c500", 0.5, 20 / 225, "grid", 1, 50.0, 55.0, 0.1, 0.0))
    push!(made, ("c500", 0.5, 20 / 225, "grid", 2, 50.0, 45.0, 0.1, 0.0))

    # new2000, q = 20/225, preferential: replicate 2 of the Buy lean is absent
    push!(made, ("new2000", -0.5, 20 / 225, "preferential", 1, 200.0, 180.0, -0.2, 0.05))
    push!(made, ("new2000", -0.5, 20 / 225, "preferential", 2, 200.0, 220.0, -0.2, 0.03))
    push!(made, ("new2000", 0.0, 20 / 225, "preferential", 1, 200.0, 190.0, 0.0, 0.0))
    push!(made, ("new2000", 0.0, 20 / 225, "preferential", 2, 200.0, 210.0, 0.0, 0.0))
    push!(made, ("new2000", 0.5, 20 / 225, "preferential", 1, 200.0, 200.0, 0.2, 0.0))

    v = pilot2verdict(made)
    @test nrow(v) == 4
    @test v.budget == ["base", "c2000", "c500", "new2000"]
    @test v.q == [20 / 225, 0.0, 20 / 225, 20 / 225]
    @test v.kind == ["preferential", "grid", "grid", "preferential"]
    @test v.target == [100.0, 200.0, 50.0, 200.0]

    # the means over the replicates and the ratios; 0.8 and 1.25 lie inside the range
    @test v.levelsell[1] ≈ 100.0 && v.levelnone[1] ≈ 80.0 && v.levelbuy[1] ≈ 125.0
    @test v.ratiosell[1] ≈ 1.0 && v.rationone[1] == 0.8 && v.ratiobuy[1] == 1.25
    @test v.returns[1] === true

    # a ratio just above 1.25 and a ratio just below 0.8
    @test v.ratiosell[2] == 0.8 && v.rationone[2] ≈ 1.05 && v.ratiobuy[2] ≈ 1.255
    @test v.returns[2] === false
    @test v.ratiosell[3] ≈ 0.795 && v.rationone[3] ≈ 1.0 && v.ratiobuy[3] ≈ 1.0
    @test v.returns[3] === false

    # a replicate is absent: the level, the ratio, and returns are missing, and the other leans keep their values
    @test v.levelsell[4] ≈ 200.0 && v.levelnone[4] ≈ 200.0 && v.ratiosell[4] ≈ 1.0
    @test ismissing(v.levelbuy[4]) && ismissing(v.ratiobuy[4]) && ismissing(v.returns[4])

    # the move during the lean and the trend at the end: means over the replicates, and settled within 0.01
    @test v.movesell[1] ≈ -0.3 && v.movebuy[1] ≈ 0.2
    @test v.trendsell[1] ≈ 0.0 && v.trendnone[1] == 0.01 && v.trendbuy[1] == -0.01
    @test v.settled[1] === true                       # 0.01 and -0.01 lie at the ends of the range
    @test v.movesell[2] ≈ -0.1 && v.movebuy[2] ≈ 0.6 && v.trendbuy[2] ≈ 0.011
    @test v.settled[2] === false                      # 0.011 lies just outside the range
    @test v.trendsell[3] ≈ 0.0 && v.settled[3] === true && v.returns[3] === false
    @test v.movesell[4] ≈ -0.2 && v.trendsell[4] ≈ 0.04 && v.trendnone[4] ≈ 0.0
    @test ismissing(v.movebuy[4]) && ismissing(v.trendbuy[4]) && ismissing(v.settled[4])

    # the level plot draws a made-up summary, and skips a summary with no row
    levelpath = joinpath(mktempdir(), "pilot2-level-target.png")
    @test pilot2levelplot(made, levelpath) == true && isfile(levelpath)
    @test pilot2levelplot(made[1:0, :], joinpath(mktempdir(), "none.png")) == false

    # two rows with the same factors are rejected
    @test_throws ArgumentError pilot2verdict(vcat(made, made[1:1, :]))
end

include(joinpath(@__DIR__, "..", "pilots", "pilot3-size.jl"))

@testset "pilot3" begin

    # the 240 cases, each with its own name: among the first 192, 96 closed, 48 empty, and 48 turnover, all with the
    # chance q = 20/225 of the baseline settings; then 48 closed cases with no price-sensitive players; and 60 cases
    # at each side
    cases = pilot3cases()
    @test length(cases) == 240
    casenames = [case.name for case in cases]
    @test length(unique(casenames)) == 240
    exits = [case.factors.exit for case in cases[1:192]]
    @test unique(exits) == ["closed", "empty", "turnover"]
    @test count(==("closed"), exits) == 96
    @test count(==("empty"), exits) == 48
    @test count(==("turnover"), exits) == 48
    @test all([case.factors.q == 20 / 225 && case.settings.pricesensitive == 20 / 225 for case in cases[1:192]])
    @test all([case.factors.exit == "closed" && case.factors.q == 0.0 && case.settings.pricesensitive == 0.0
        for case in cases[193:240]])
    sides = [case.settings.side for case in cases]
    @test unique(sides) == [64, 128, 256, 512]
    for side in [64, 128, 256, 512]
        @test count(==(side), sides) == 60
    end

    # the first case: exit closed, q = 20/225, J = 0, 64 x 64 traders, preferential graph, replicate 1, no lean
    c1 = cases[1]
    @test c1.name == "closed-J0-s64-preferential-r1"
    @test c1.settings.side == 64 && c1.settings.exit == "closed" && c1.settings.conformity == 0.0
    @test c1.settings.kind == "preferential" && c1.settings.seed == 1 && c1.settings.graphseed == 1
    @test c1.settings.lean == 0.0 && c1.settings.pricesensitive == 20 / 225
    @test c1.settings == withreplicate(merge(baselinesettings(), (side = 64, kind = "preferential",
        exit = "closed", conformity = 0.0)), 1)
    @test c1.phases == [(steps = 10000,)]
    @test c1.snapshots == [10000]
    @test c1.factors == (exit = "closed", q = 20 / 225, J = 0.0, side = 64, traders = 4096, kind = "preferential",
        r = 1)

    # the first case with no price-sensitive players: the closed market with q = 0, and every other setting from the
    # baseline settings
    c193 = cases[193]
    @test c193.name == "closed-q0-J0-s64-preferential-r1"
    @test c193.factors == (exit = "closed", q = 0.0, J = 0.0, side = 64, traders = 4096, kind = "preferential", r = 1)
    @test c193.settings == merge(c1.settings, (pricesensitive = 0.0,))
    @test c193.settings.pricesensitive == 0.0 && c193.settings.exit == "closed" && c193.settings.lean == 0.0
    @test c193.phases == [(steps = 10000,)] && c193.snapshots == [10000]

    # the order of the cases: block, then J, then the side, then the graph, then the replicate
    @test cases[2].name == "closed-J0-s64-preferential-r2"
    @test cases[3].name == "closed-J0-s64-grid-r1"
    @test cases[5].name == "closed-J0-s128-preferential-r1"
    @test cases[13].name == "closed-J0-s512-preferential-r1"
    @test cases[17].name == "closed-J1-s64-preferential-r1"
    @test cases[81].name == "closed-J6-s64-preferential-r1"
    @test cases[97].name == "empty-J0-s64-preferential-r1"
    @test cases[145].name == "turnover-J0-s64-preferential-r1"
    @test cases[192].name == "turnover-J4-s512-grid-r2"
    @test cases[194].name == "closed-q0-J0-s64-preferential-r2"
    @test cases[195].name == "closed-q0-J0-s64-grid-r1"
    @test cases[209].name == "closed-q0-J2-s64-preferential-r1"
    @test cases[225].name == "closed-q0-J4-s64-preferential-r1"
    @test cases[240].name == "closed-q0-J4-s512-grid-r2"
    @test sort(unique([case.factors.J for case in cases[1:96]])) == [0.0, 1.0, 2.0, 3.0, 4.0, 6.0]
    @test sort(unique([case.factors.J for case in cases[97:192]])) == [0.0, 2.0, 4.0]
    @test sort(unique([case.factors.J for case in cases[193:240]])) == [0.0, 2.0, 4.0]

    # a turnover case uses the turnover chance of the baseline settings
    @test cases[145].settings.exit == "turnover" && cases[145].settings.turnover == 0.001

    # every case: the baseline settings with the side, the graph, the exit rule, q, J, and the seeds of its factors
    for case in cases
        f = case.factors
        expected = withreplicate(merge(baselinesettings(), (side = f.side, kind = f.kind, exit = f.exit,
            pricesensitive = f.q, conformity = f.J)), f.r)
        @test case.settings == expected
        @test f.traders == f.side^2
        @test case.phases == [(steps = 10000,)] && case.snapshots == [10000]
    end

    # the small cases: sides 16, 32, 64, and 128, and one phase of 100 steps
    small = pilot3cases(; side = 16, shrink = 100)
    @test length(small) == 240
    @test unique([case.settings.side for case in small]) == [16, 32, 64, 128]
    @test all([case.phases == [(steps = 100,)] && case.snapshots == [100] for case in small])
    @test small[1].name == "closed-J0-s16-preferential-r1"
    @test small[1].factors.traders == 256
    @test_throws ArgumentError pilot3cases(; shrink = 0)
    @test_throws ArgumentError pilot3cases(; shrink = 2501)          # a phase of 3 steps
    @test_throws ArgumentError pilot3cases(; shrink = 10001)
    @test pilot3cases(; side = 16, shrink = 2500)[1].phases == [(steps = 4,)]

    # the smoke run: the first 8 cases, at 16 x 16 and 32 x 32 traders and 100 steps, as main() runs them
    folder = mktempdir()
    @test runcases(small[1:8], folder; binevery = 100) == 8
    table = pilot3summary(folder, small[1:8])
    @test nrow(table) == 8
    @test names(table) == ["name", "exit", "q", "J", "side", "traders", "kind", "r", "volatility", "volatilityearly",
        "zeros", "netmean", "netvariance", "netabsmean", "scaledvariance", "netlag1", "activity", "nonzero",
        "pricefinal", "pricemin", "pricemax", "canbuyfinal", "cansellfinal", "left"]
    @test table.name == [case.name for case in small[1:8]]
    @test table.q == fill(20 / 225, 8)
    @test table.traders == [256, 256, 256, 256, 1024, 1024, 1024, 1024]
    @test all(table.volatility .> 0.0) && all(table.pricemin .> 0.0)
    @test all(table.left .== 0)                       # in the closed market no player leaves

    # the summary reads the record and the bins of the first case at the windows of the run
    loaded = loadcase(joinpath(folder, small[1].name))
    price = loaded.record.price
    @test table.volatility[1] == volatility([windowrates(price, 51:100)])
    @test table.volatilityearly[1] == volatility([windowrates(price, 26:50)])
    @test table.zeros[1] == zeroshare([windowrates(price, 51:100)])
    net = loaded.record.buyshare[51:100] .- loaded.record.sellshare[51:100]
    @test table.netmean[1] ≈ mean(net)
    @test table.netvariance[1] ≈ var(net; corrected = false)
    @test table.netabsmean[1] ≈ mean(abs.(net))
    @test table.scaledvariance[1] ≈ table.netvariance[1] * (256 - loaded.record.pricesensitive[100])
    @test isequal(table.netlag1[1], autocorrelation(net, 1))
    @test table.activity[1] ≈ mean(loaded.record.buyshare[51:100] .+ loaded.record.sellshare[51:100])
    @test table.nonzero[1] == loaded.bins.nonzero[loaded.bins.step .== 100][1]
    @test table.pricefinal[1] == price[100]
    @test table.pricemin[1] == minimum(price) && table.pricemax[1] == maximum(price)
    @test table.canbuyfinal[1] == loaded.record.canbuy[100]
    @test table.cansellfinal[1] == loaded.record.cansell[100]

    # a saved case built by hand, with one phase of 100 steps; the second half is steps 51 to 100 and the second
    # quarter is steps 26 to 50, and the prices and the shares differ between the first quarter, the second quarter,
    # and the second half, so that a window shifted by one step gives other values
    hand = small[1]
    price = fill(150.0, 100)
    price[10] = 300.0                                 # the highest price of the run, in the first quarter
    price[20] = 20.0                                  # the lowest price of the run, in the first quarter
    for k in 25:50
        if (isodd(k) == true)
            price[k] = 110.0                          # steps 26 to 50: 12 rates log(1.1) and 13 rates log(1/1.1)
        else
            price[k] = 100.0
        end
    end
    price[51:60] .= 100.0                             # steps 51 to 60: 10 rates of 0.0, the price does not change
    for k in 61:100
        if (isodd(k) == true)
            price[k] = 102.0                          # steps 61 to 100: 20 rates log(1.02) and 20 rates log(1/1.02)
        else
            price[k] = 100.0
        end
    end
    buyshare = fill(0.5, 100)
    sellshare = fill(0.1, 100)                        # steps 1 to 50: net intention 0.4, activity 0.6
    for k in 51:100
        if (isodd(k) == true)
            buyshare[k] = 0.4                         # net intention 0.3, activity 0.5
            sellshare[k] = 0.1
        else
            buyshare[k] = 0.1                         # net intention -0.1, activity 0.3
            sellshare[k] = 0.2
        end
    end
    canbuy = fill(0.5, 100)
    canbuy[99] = 0.75
    canbuy[100] = 0.25
    cansell = fill(0.5, 100)
    cansell[99] = 0.75
    cansell[100] = 0.125
    record = DataFrame(step = collect(1:100), price = price, buyshare = buyshare, sellshare = sellshare,
        buys = zeros(Int64, 100), sells = zeros(Int64, 100), matched = zeros(Int64, 100), dealer = zeros(Int64, 100),
        filled = zeros(Int64, 100), canceled = zeros(Int64, 100), rejected = zeros(Int64, 100),
        buyqueue = zeros(Int64, 100), sellqueue = zeros(Int64, 100), left = vcat(fill(1, 50), fill(2, 50)),
        canbuy = canbuy, cansell = cansell, pricesensitive = collect(1:100), panicsocial = zeros(Int64, 100),
        meansignal = zeros(100), meanslope = zeros(100), meanholdshare = fill(1 / 3, 100))
    nonzero = [0.9, 0.8, 0.2, 0.4]                    # rows at steps 25, 50, 75, and 100
    bins = DataFrame(step = [25, 50, 75, 100], sell4 = zeros(4), sell3 = zeros(4), sell2 = zeros(4), sell1 = zeros(4),
        zero = 1.0 .- nonzero, buy1 = nonzero, buy2 = zeros(4), buy3 = zeros(4), buy4 = zeros(4), nonzero = nonzero)
    leavers = DataFrame(step = Int64[], seat = Int64[], age = Int64[], pricesensitive = Bool[], meansignal = Float64[],
        slope = Float64[], holdshare = Float64[], rest = Float64[], cash = Float64[], holdings = Int64[])
    result = (record = record, colorcounts = zeros(Int64, 100, 5), snapshots = NamedTuple[], leavers = leavers,
        bins = bins)
    handfolder = mktempdir()
    savecase(joinpath(handfolder, hand.name), hand, result, "handmade")
    row = pilot3summary(handfolder, [hand])[1, :]
    @test row.name == "closed-J0-s16-preferential-r1"
    @test row.exit == "closed" && row.q == 20 / 225 && row.J == 0.0 && row.side == 16 && row.traders == 256
    @test row.kind == "preferential" && row.r == 1
    @test row.volatility ≈ sqrt(0.8) * log(1.02)      # 40 rates of size log(1.02) and 10 of 0.0, mean 0
    @test row.volatilityearly ≈ log(1.1) * sqrt(624 / 625)    # mean -log(1.1) / 25
    @test row.zeros == 0.2                            # 10 of the 50 steps of the second half
    @test row.netmean ≈ 0.1
    @test row.netvariance ≈ 0.04
    @test row.netabsmean ≈ 0.2
    @test row.scaledvariance ≈ 0.04 * 156             # 256 traders, 100 of them price-sensitive at step 100
    @test row.netlag1 ≈ -1.0
    @test row.activity ≈ 0.4
    @test row.nonzero ≈ 0.3                           # the rows at steps 75 and 100
    @test row.pricefinal == 100.0
    @test row.pricemin == 20.0
    @test row.pricemax == 300.0
    @test row.canbuyfinal == 0.25
    @test row.cansellfinal == 0.125
    @test row.left == 150

    # the same record saved for the first small case with no price-sensitive players: the row carries q = 0 and the
    # name with q0, and every one of the 256 traders is a social player at step 100
    hand0 = small[193]
    @test hand0.name == "closed-q0-J0-s16-preferential-r1"
    record0 = copy(record)
    record0.pricesensitive .= 0
    savecase(joinpath(handfolder, hand0.name), hand0, merge(result, (record = record0,)), "handmade")
    row0 = pilot3summary(handfolder, [hand0])[1, :]
    @test row0.name == "closed-q0-J0-s16-preferential-r1"
    @test row0.exit == "closed" && row0.q == 0.0 && row0.J == 0.0 && row0.traders == 256
    @test row0.volatility == row.volatility && row0.netvariance == row.netvariance
    @test row0.scaledvariance ≈ 0.04 * 256

    # a summary of a case whose saved run has other settings stops with an error, a changed q included
    changed = merge(hand, (settings = merge(hand.settings, (conformity = 2.0,)),))
    @test_throws ArgumentError pilot3summary(handfolder, [changed])
    changed = merge(hand, (settings = merge(hand.settings, (pricesensitive = 0.0,)),))
    @test_throws ArgumentError pilot3summary(handfolder, [changed])

    # the verdict of the smoke run: the closed market at J = 0 on each graph, with two sizes each
    verdict = pilot3verdict(table)
    @test verdict isa DataFrame
    @test nrow(verdict) == 2
    @test names(verdict) == ["exit", "q", "J", "kind", "sizes", "slope", "slopebase", "slopechange", "volatility256",
        "varianceratio", "stops", "grows", "unsettled", "zerosmax"]
    @test verdict.exit == ["closed", "closed"] && verdict.J == [0.0, 0.0] && verdict.kind == ["preferential", "grid"]
    @test verdict.q == [20 / 225, 20 / 225]
    @test verdict.sizes == [2, 2]
    @test all(ismissing.(verdict.volatility256))
    small1 = (table.volatility[1] + table.volatility[2]) / 2
    large1 = (table.volatility[5] + table.volatility[6]) / 2
    @test verdict.slope[1] ≈ loglogslope([256.0, 1024.0], [small1, large1])
    @test verdict.slopebase == verdict.slope            # a row at J = 0 is its own base
    @test verdict.slopechange == [0.0, 0.0]
    @test verdict.stops[1] === (verdict.slope[1] > -0.25)
    smallvariance = (table.scaledvariance[1] + table.scaledvariance[2]) / 2
    largevariance = (table.scaledvariance[5] + table.scaledvariance[6]) / 2
    @test verdict.varianceratio[1] ≈ largevariance / smallvariance
    @test verdict.grows[1] === (verdict.varianceratio[1] > 4.0)
    @test verdict.zerosmax[1] == maximum(table.zeros[[1, 2, 5, 6]])
    @test verdict.zerosmax[2] == maximum(table.zeros[[3, 4, 7, 8]])

    # the plots of the smoke run: the volatility plot and the scaled-variance plot of each graph
    paths = pilot3plots(folder, table)
    @test length(paths) == 4
    @test sort(basename.(paths)) == ["pilot3-scaledvariance-grid.png", "pilot3-scaledvariance-preferential.png",
        "pilot3-volatility-grid.png", "pilot3-volatility-preferential.png"]
    @test all(isfile.(paths))

    # a value is usable on a logarithmic axis when it is a finite number above 0
    @test pilot3positive(0.5) == true
    @test pilot3positive(0.0) == false && pilot3positive(-1.0) == false
    @test pilot3positive(NaN) == false && pilot3positive(Inf) == false && pilot3positive(missing) == false

    # the tick marks of a logarithmic axis: 1, 2, and 5 times a power of 10, from below the smallest value to above the
    # largest value
    axis = pilot3logticks(0.0012, 0.0031)
    @test axis.ticks == [0.001, 0.002, 0.005] && axis.labels == ["0.001", "0.002", "0.005"]
    @test axis.limits == (0.001, 0.005)
    axis = pilot3logticks(0.01, 0.01)
    @test axis.ticks == [0.005, 0.01, 0.02] && axis.limits == (0.005, 0.02)
    axis = pilot3logticks(0.3, 4.5)
    @test axis.ticks == [0.2, 0.5, 1.0, 2.0, 5.0] && axis.labels == ["0.2", "0.5", "1", "2", "5"]
    @test_throws InexactError pilot3logticks(0.0, 1.0)
    @test_throws DomainError pilot3logticks(-1.0, 1.0)

    # the verdict arithmetic on a made-up summary; Q is the chance q = 20/225 of the baseline settings
    Q = 20 / 225
    made = DataFrame(exit = String[], q = Float64[], J = Float64[], kind = String[], traders = Int64[], r = Int64[],
        volatility = Float64[], volatilityearly = Float64[], scaledvariance = Float64[], zeros = Float64[])

    # closed, q = Q, J = 0, preferential: the mean volatility over the replicates is traders^(-1/2), with the
    # replicates at 0.5 and 1.5 times the mean at the smallest size and at 0.9 and 1.1 times the mean at the other
    # sizes; the mean scaled variance grows from 1 to exactly 4; at the smallest size, the volatility of the second
    # quarter is exactly twice the volatility of the second half, which is not unsettled
    push!(made, ("closed", Q, 0.0, "preferential", 4096, 1, 0.5 / 64, 2 * (0.5 / 64), 0.5, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 4096, 2, 1.5 / 64, 1.5 / 64, 1.5, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 16384, 1, 0.9 / 128, 0.9 / 128, 2.0, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 16384, 2, 1.1 / 128, 1.1 / 128, 2.0, 0.3))
    push!(made, ("closed", Q, 0.0, "preferential", 65536, 1, 0.9 / 256, 0.9 / 256, 3.0, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 65536, 2, 1.1 / 256, 1.1 / 256, 3.0, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 262144, 1, 0.9 / 512, 0.9 / 512, 4.0, 0.1))
    push!(made, ("closed", Q, 0.0, "preferential", 262144, 2, 1.1 / 512, 1.1 / 512, 4.0, 0.2))

    # closed, q = Q, J = 2, preferential: the same volatility at every size; the scaled variance grows from 1 to 4.5;
    # one case has a volatility of the second quarter just above twice the volatility of the second half
    push!(made, ("closed", Q, 2.0, "preferential", 4096, 1, 0.01, 0.01, 1.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 4096, 2, 0.01, 0.01, 1.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 16384, 1, 0.01, 0.01, 2.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 16384, 2, 0.01, 0.01, 2.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 65536, 1, 0.01, 0.01, 3.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 65536, 2, 0.01, 0.021, 3.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 262144, 1, 0.01, 0.01, 4.0, 0.05))
    push!(made, ("closed", Q, 2.0, "preferential", 262144, 2, 0.01, 0.01, 5.0, 0.05))

    # empty, q = Q, J = 0, grid: one size only
    push!(made, ("empty", Q, 0.0, "grid", 4096, 1, 0.02, 0.02, 1.0, 0.0))
    push!(made, ("empty", Q, 0.0, "grid", 4096, 2, 0.03, 0.03, 2.0, 0.4))

    # turnover, q = Q, J = 2, grid: the price does not move at 16,384 traders, the scaled variance is 0 at the
    # smallest size, and replicate 2 is absent at 65,536 traders
    push!(made, ("turnover", Q, 2.0, "grid", 4096, 1, 0.02, 0.02, 0.0, 0.1))
    push!(made, ("turnover", Q, 2.0, "grid", 4096, 2, 0.02, 0.02, 0.0, 0.1))
    push!(made, ("turnover", Q, 2.0, "grid", 16384, 1, 0.0, 0.0, 1.0, 1.0))
    push!(made, ("turnover", Q, 2.0, "grid", 16384, 2, 0.0, 0.0, 1.0, 1.0))
    push!(made, ("turnover", Q, 2.0, "grid", 65536, 1, 0.005, 0.005, 3.0, 0.2))

    # closed, q = Q, J = 4, preferential: the mean volatility is proportional to traders^(-0.1), so that the slope
    # -0.1 sits 0.4 above the slope -1/2 of the row at J = 0 with the same q
    push!(made, ("closed", Q, 4.0, "preferential", 4096, 1, 0.01, 0.01, 1.0, 0.0))
    push!(made, ("closed", Q, 4.0, "preferential", 4096, 2, 0.01, 0.01, 1.0, 0.0))
    push!(made, ("closed", Q, 4.0, "preferential", 16384, 1, 0.01 * 4.0^(-0.1), 0.01, 1.0, 0.0))
    push!(made, ("closed", Q, 4.0, "preferential", 16384, 2, 0.01 * 4.0^(-0.1), 0.01, 1.0, 0.0))

    # closed, q = 0, J = 4, preferential: the slope is -0.3, and the summary holds no row at q = 0 and J = 0, so the
    # row at J = 0 with q = Q does not serve as its base
    push!(made, ("closed", 0.0, 4.0, "preferential", 4096, 1, 0.01, 0.01, 1.0, 0.0))
    push!(made, ("closed", 0.0, 4.0, "preferential", 4096, 2, 0.01, 0.01, 1.0, 0.0))
    push!(made, ("closed", 0.0, 4.0, "preferential", 16384, 1, 0.01 * 4.0^(-0.3), 0.01, 1.0, 0.0))
    push!(made, ("closed", 0.0, 4.0, "preferential", 16384, 2, 0.01 * 4.0^(-0.3), 0.01, 1.0, 0.0))

    v = pilot3verdict(made)
    @test nrow(v) == 6
    @test v.exit == ["closed", "closed", "empty", "turnover", "closed", "closed"]
    @test v.q == [Q, Q, Q, Q, Q, 0.0]
    @test v.J == [0.0, 2.0, 0.0, 2.0, 4.0, 4.0]
    @test v.kind == ["preferential", "preferential", "grid", "grid", "preferential", "preferential"]
    @test v.sizes == [4, 4, 1, 3, 2, 2]

    # volatility proportional to traders^(-1/2): the slope is -1/2, and the volatility still falls; the row at J = 0
    # is its own base
    @test v.slope[1] ≈ -0.5
    @test v.slopebase[1] == v.slope[1] && v.slopechange[1] == 0.0
    @test v.stops[1] === false
    @test v.volatility256[1] ≈ 1 / 256
    @test v.varianceratio[1] == 4.0
    @test v.grows[1] === false                        # a ratio of exactly 4 does not grow
    @test v.unsettled[1] === false                    # exactly twice is not more than twice
    @test v.zerosmax[1] == 0.3

    # the same volatility at every size: the slope is 0, 1/2 above the slope of the row at J = 0, and the volatility
    # stops falling
    @test isapprox(v.slope[2], 0.0; atol = 1e-12)
    @test v.slopebase[2] ≈ -0.5
    @test v.slopechange[2] ≈ 0.5
    @test v.stops[2] === true
    @test v.volatility256[2] == 0.01
    @test v.varianceratio[2] == 4.5
    @test v.grows[2] === true
    @test v.unsettled[2] === true
    @test v.zerosmax[2] == 0.05

    # one size: no slope, no base, no change, no ratio, and no case at 65,536 traders
    @test ismissing(v.slope[3]) && ismissing(v.stops[3])
    @test ismissing(v.slopebase[3]) && ismissing(v.slopechange[3])
    @test ismissing(v.varianceratio[3]) && ismissing(v.grows[3])
    @test ismissing(v.volatility256[3])
    @test v.unsettled[3] === false
    @test v.zerosmax[3] == 0.4

    # a mean volatility of 0 at one size gives no slope; a scaled variance of 0 at the smallest size gives no ratio;
    # the mean at 65,536 traders is the one replicate present
    @test ismissing(v.slope[4]) && ismissing(v.stops[4])
    @test ismissing(v.varianceratio[4]) && ismissing(v.grows[4])
    @test v.volatility256[4] == 0.005
    @test v.unsettled[4] === false
    @test v.zerosmax[4] == 1.0

    # the summary holds no row of turnover at J = 0 on the grid: no base and no change
    @test ismissing(v.slopebase[4]) && ismissing(v.slopechange[4])

    # the slope -0.1 against the base -1/2 of the row at J = 0 with the same q: a change of 0.4
    @test v.slope[5] ≈ -0.1
    @test v.slopebase[5] ≈ -0.5
    @test v.slopechange[5] ≈ 0.4
    @test v.stops[5] === true
    @test v.varianceratio[5] == 1.0 && v.grows[5] === false

    # no row at q = 0 and J = 0: no base and no change, although a row at J = 0 with q = Q exists
    @test v.slope[6] ≈ -0.3
    @test ismissing(v.slopebase[6]) && ismissing(v.slopechange[6])
    @test v.stops[6] === false

    # the means over the replicates: one row for each exit rule, q, J, graph, and number of traders
    means = pilot3means(made)
    @test nrow(means) == 16
    @test names(means) == ["exit", "q", "J", "kind", "traders", "volatility", "scaledvariance"]
    @test means.traders[1:4] == [4096, 16384, 65536, 262144]
    @test means.volatility[1] ≈ 1 / 64 && means.scaledvariance[1] == 1.0
    @test means.volatility[12] == 0.005 && means.scaledvariance[12] == 3.0
    @test means.q[15] == 0.0 && means.J[15] == 4.0 && means.volatility[15] == 0.01

    # the sizes of one combination, smallest first, and an absent combination with no sizes
    sizes = pilot3sizes(means, "closed", Q, 0.0, "preferential")
    @test sizes.traders == [4096, 16384, 65536, 262144]
    @test sizes.volatility ≈ [1 / 64, 1 / 128, 1 / 256, 1 / 512]
    @test sizes.scaledvariance == [1.0, 2.0, 3.0, 4.0]
    @test isempty(pilot3sizes(means, "closed", 0.0, 0.0, "preferential").traders)

    # the slope of the sizes: -1/2 for a volatility proportional to traders^(-1/2), and missing with one size or a
    # volatility of 0
    @test pilot3slope((traders = [256, 1024], volatility = [0.02, 0.01])) ≈ -0.5
    @test ismissing(pilot3slope((traders = [256], volatility = [0.02])))
    @test ismissing(pilot3slope((traders = [256, 1024], volatility = [0.02, 0.0])))

    # the words of the chance q in a plot title
    @test pilot3qwords(0.0) == "no price-sensitive players"
    @test pilot3qwords(Q) == "each player is price-sensitive with the chance 20/225"

    # the same verdict from the made-up summary read back from a CSV file
    csvpath = joinpath(mktempdir(), "made.csv")
    CSV.write(csvpath, made)
    @test isequal(pilot3verdict(CSV.read(csvpath, DataFrame)), v)

    # the plots of the made-up summary: values of 0 are left out of the logarithmic axes without an error, and a
    # graph with no case of the closed market has no scaled-variance plot
    plotfolder = mktempdir()
    @test pilot3volatilityplot(made, "grid", joinpath(plotfolder, "volatility-grid.png")) == true
    @test pilot3volatilityplot(made, "preferential", joinpath(plotfolder, "volatility-preferential.png")) == true
    @test pilot3varianceplot(made, "preferential", joinpath(plotfolder, "variance-preferential.png")) == true
    @test pilot3varianceplot(made, "grid", joinpath(plotfolder, "variance-grid.png")) == false
    @test isfile(joinpath(plotfolder, "volatility-grid.png"))
    @test isfile(joinpath(plotfolder, "variance-preferential.png"))
    @test isfile(joinpath(plotfolder, "variance-grid.png")) == false
    @test pilot3volatilityplot(made[1:0, :], "grid", joinpath(plotfolder, "none.png")) == false

    # three markets on the grid: the volatility plot fills the fourth place with an empty frame
    three = vcat(made, DataFrame(exit = ["closed"], q = [Q], J = [0.0], kind = ["grid"], traders = [4096], r = [1],
        volatility = [0.01], volatilityearly = [0.01], scaledvariance = [1.0], zeros = [0.0]))
    @test pilot3volatilityplot(three, "grid", joinpath(plotfolder, "volatility-three.png")) == true
    @test isfile(joinpath(plotfolder, "volatility-three.png"))

    # a mean scaled variance that is not a finite number above 0 at the largest size gives no ratio and no grows:
    # NaN at the largest size at J = 1, and 0 at the largest size at J = 3
    flat = DataFrame(exit = String[], q = Float64[], J = Float64[], kind = String[], traders = Int64[], r = Int64[],
        volatility = Float64[], volatilityearly = Float64[], scaledvariance = Float64[], zeros = Float64[])
    push!(flat, ("closed", Q, 1.0, "grid", 4096, 1, 0.02, 0.02, 1.0, 0.0))
    push!(flat, ("closed", Q, 1.0, "grid", 16384, 1, 0.01, 0.01, NaN, 0.0))
    push!(flat, ("closed", Q, 3.0, "grid", 4096, 1, 0.02, 0.02, 1.0, 0.0))
    push!(flat, ("closed", Q, 3.0, "grid", 16384, 1, 0.01, 0.01, 0.0, 0.0))
    w = pilot3verdict(flat)
    @test w.J == [1.0, 3.0]
    @test ismissing(w.varianceratio[1]) && ismissing(w.grows[1])
    @test ismissing(w.varianceratio[2]) && ismissing(w.grows[2])
    @test w.slope[1] ≈ -0.5 && w.slope[2] ≈ -0.5

    # a panel of the scaled-variance plot with no line, the closed market with q = 0 on the grid, whose mean is NaN,
    # is left out without an error, with its one replicate point above 0
    dropped = vcat(flat, DataFrame(exit = ["closed", "closed"], q = [0.0, 0.0], J = [0.0, 0.0],
        kind = ["grid", "grid"], traders = [4096, 4096], r = [1, 2], volatility = [0.01, 0.01],
        volatilityearly = [0.01, 0.01], scaledvariance = [NaN, 1e-9], zeros = [0.0, 0.0]))
    @test pilot3varianceplot(dropped, "grid", joinpath(plotfolder, "variance-dropped.png")) == true

    # rows out of the order of the sizes, with 65,536 traders the first of two sizes in one row and the second of
    # three sizes in the other: the slope, volatility256, and the ratio follow the numbers of traders, not the order
    # of the rows
    shuffled = DataFrame(exit = String[], q = Float64[], J = Float64[], kind = String[], traders = Int64[],
        r = Int64[], volatility = Float64[], volatilityearly = Float64[], scaledvariance = Float64[], zeros = Float64[])
    push!(shuffled, ("closed", Q, 0.0, "preferential", 262144, 2, 1.1 / 512, 1.1 / 512, 4.0, 0.0))
    push!(shuffled, ("closed", Q, 0.0, "preferential", 65536, 1, 0.9 / 256, 0.9 / 256, 2.0, 0.0))
    push!(shuffled, ("closed", Q, 0.0, "preferential", 262144, 1, 0.9 / 512, 0.9 / 512, 4.0, 0.0))
    push!(shuffled, ("closed", Q, 0.0, "preferential", 65536, 2, 1.1 / 256, 1.1 / 256, 2.0, 0.0))
    push!(shuffled, ("empty", Q, 2.0, "grid", 65536, 1, 0.004, 0.004, 3.0, 0.0))
    push!(shuffled, ("empty", Q, 2.0, "grid", 262144, 1, 0.002, 0.002, 6.0, 0.0))
    push!(shuffled, ("empty", Q, 2.0, "grid", 16384, 1, 0.008, 0.008, 1.0, 0.0))
    s = pilot3verdict(shuffled)
    @test s.exit == ["closed", "empty"] && s.sizes == [2, 3]
    @test s.slope[1] ≈ -0.5 && s.slope[2] ≈ -0.5
    @test s.volatility256[1] ≈ 1 / 256
    @test s.volatility256[2] == 0.004
    @test s.varianceratio[1] == 2.0
    @test s.varianceratio[2] == 6.0

    # two rows with the same factors are rejected
    @test_throws ArgumentError pilot3verdict(vcat(made, made[1:1, :]))
end

include(joinpath(@__DIR__, "..", "pilots", "pilot4-growth-rates.jl"))

@testset "pilot4" begin

    # the 22 cases, each with its own name, in the order of the brief and the ruling: the baseline market on the four
    # graphs with replicates 1 and 2, then 14 scan cases on the preferential-attachment graph, each one setting away
    # from the baseline, the last two with fewer price-sensitive players
    cases = pilot4cases()
    @test length(cases) == 22
    casenames = [case.name for case in cases]
    @test length(unique(casenames)) == 22
    @test casenames == ["baseline-grid-r1", "baseline-grid-r2", "baseline-random-r1", "baseline-random-r2",
        "baseline-preferential-r1", "baseline-preferential-r2", "baseline-smallworld-r1", "baseline-smallworld-r2",
        "scan-mu-1-preferential-r1", "scan-mu1-preferential-r1", "scan-mu2-preferential-r1", "scan-J1-preferential-r1",
        "scan-J2-preferential-r1", "scan-J4-preferential-r1", "scan-depth1-preferential-r1",
        "scan-depth20-preferential-r1", "scan-nu0.001-preferential-r1", "scan-nu0.05-preferential-r1",
        "scan-turnover-preferential-r1", "scan-closed-preferential-r1", "scan-q0-preferential-r1",
        "scan-q5-preferential-r1"]

    # 8 baseline cases and 14 scan cases; 2 cases on the grid, the random graph, and the small-world graph, and 16 on
    # the preferential-attachment graph, every scan case with replicate 1
    groups = [case.factors.group for case in cases]
    @test count(==("baseline"), groups) == 8
    @test count(==("scan"), groups) == 14
    @test groups == vcat(fill("baseline", 8), fill("scan", 14))
    kinds = [case.settings.kind for case in cases]
    @test count(==("grid"), kinds) == 2 && count(==("random"), kinds) == 2 && count(==("smallworld"), kinds) == 2
    @test count(==("preferential"), kinds) == 16
    @test [case.factors.r for case in cases[1:8]] == [1, 2, 1, 2, 1, 2, 1, 2]
    @test all([case.settings.kind == "preferential" && case.factors.r == 1 for case in cases[9:22]])

    # the first case: the baseline market on the grid, replicate 1, one phase of 30,000 steps
    c1 = cases[1]
    @test c1.name == "baseline-grid-r1"
    @test c1.settings == withreplicate(merge(baselinesettings(), (kind = "grid",)), 1)
    @test c1.settings.side == 256 && c1.settings.exit == "empty" && c1.settings.hold == 0.0
    @test c1.settings.conformity == 0.0 && c1.settings.depth == 5.0 && c1.settings.news == 0.01
    @test c1.settings.seed == 1 && c1.settings.graphseed == 1 && c1.settings.lean == 0.0
    @test c1.settings.pricesensitive == 20 / 225
    @test c1.phases == [(steps = 30000,)]
    @test c1.snapshots == [30000]
    @test c1.factors == (group = "baseline", exit = "empty", mu = 0.0, J = 0.0, depth = 5.0, nu = 0.01, q = 20 / 225,
        kind = "grid", r = 1)

    # every case: the baseline settings with the factors of the case, and one phase of 30,000 steps
    for case in cases
        f = case.factors
        expected = withreplicate(merge(baselinesettings(), (kind = f.kind, exit = f.exit, hold = f.mu,
            conformity = f.J, depth = f.depth, news = f.nu, pricesensitive = f.q)), f.r)
        @test case.settings == expected
        @test case.phases == [(steps = 30000,)] && case.snapshots == [30000]
    end

    # a baseline case changes only the graph and the seeds of the baseline settings
    for case in cases[1:8]
        @test case.settings == withreplicate(merge(baselinesettings(), (kind = case.factors.kind,)), case.factors.r)
    end

    # each scan case changes exactly one setting of the baseline market on the preferential-attachment graph with
    # replicate 1, the baseline settings themselves
    base = baselinesettings()
    changed = Symbol[]
    for case in cases[9:22]
        differ = [field for field in keys(base) if case.settings[field] != base[field]]
        @test length(differ) == 1
        push!(changed, differ[1])
    end
    @test changed == [:hold, :hold, :hold, :conformity, :conformity, :conformity, :depth, :depth, :news, :news, :exit,
        :exit, :pricesensitive, :pricesensitive]
    @test [case.settings.hold for case in cases[9:11]] == [-1.0, 1.0, 2.0]
    @test [case.settings.conformity for case in cases[12:14]] == [1.0, 2.0, 4.0]
    @test [case.settings.depth for case in cases[15:16]] == [1.0, 20.0]
    @test [case.settings.news for case in cases[17:18]] == [0.001, 0.05]
    @test [case.settings.exit for case in cases[19:20]] == ["turnover", "closed"]
    @test cases[19].settings.turnover == 0.001
    @test cases[9].factors == (group = "scan", exit = "empty", mu = -1.0, J = 0.0, depth = 5.0, nu = 0.01,
        q = 20 / 225, kind = "preferential", r = 1)

    # the two cases with fewer price-sensitive players: the chance q = 0 and q = 5/225, every other setting as in the
    # baseline market on the preferential-attachment graph with replicate 1
    @test [case.settings.pricesensitive for case in cases[21:22]] == [0.0, 5 / 225]
    for case in cases[21:22]
        @test case.settings == merge(baselinesettings(), (pricesensitive = case.factors.q,))
    end
    @test cases[21].factors == (group = "scan", exit = "empty", mu = 0.0, J = 0.0, depth = 5.0, nu = 0.01, q = 0.0,
        kind = "preferential", r = 1)
    @test cases[22].factors == (group = "scan", exit = "empty", mu = 0.0, J = 0.0, depth = 5.0, nu = 0.01,
        q = 5 / 225, kind = "preferential", r = 1)
    @test all([case.factors.q == 20 / 225 for case in cases[1:20]])

    # the small cases: 16 x 16 traders and one phase of 300 steps, with the same names
    small = pilot4cases(; side = 16, shrink = 100)
    @test length(small) == 22
    @test [case.name for case in small] == casenames
    @test all([case.phases == [(steps = 300,)] && case.snapshots == [300] && case.settings.side == 16
        for case in small])
    @test_throws ArgumentError pilot4cases(; shrink = 0)
    @test_throws ArgumentError pilot4cases(; shrink = 30001)

    # the windows of a run: the steps of the statistics, the middle third, the last third, and the first fifteenth of
    # the run after the start of the last third
    w = pilot4windows(30000)
    @test w.stats == 10001:30000 && w.first == 10001:20000 && w.last == 20001:30000 && w.trace == 20001:22000
    w = pilot4windows(300)
    @test w.stats == 101:300 && w.first == 101:200 && w.last == 201:300 && w.trace == 201:220

    # the smoke run: the first 4 cases, at 16 x 16 traders and 300 steps, as main() runs them
    folder = mktempdir()
    @test runcases(small[1:4], folder; binevery = 100) == 4
    table = pilot4summary(folder, small[1:4])
    @test nrow(table) == 10                           # two rows per case, then the two SPY rows of spy-facts.csv
    @test names(table) == ["name", "group", "exit", "mu", "J", "depth", "nu", "q", "kind", "r", "label", "block", "n",
        "volatility", "kurtosis", "tail3", "tail5", "hill", "zeros", "acf1", "acfmax", "absacf1", "absacf10",
        "absacf50", "absacf100", "realistic", "activity", "volatilityfirst", "volatilitylast"]
    @test table.name == ["baseline-grid-r1", "baseline-grid-r1", "baseline-grid-r2", "baseline-grid-r2",
        "baseline-random-r1", "baseline-random-r1", "baseline-random-r2", "baseline-random-r2", "SPY", "SPY"]
    @test table.label == table.name
    @test table.block == [1, 10, 1, 10, 1, 10, 1, 10, 1, 10]
    @test table.n[1:8] == [200, 20, 200, 20, 200, 20, 200, 20]
    @test isequal(table.group, vcat(fill("baseline", 8), [missing, missing]))
    @test isequal(table.kind, vcat(fill("grid", 4), fill("random", 4), [missing, missing]))
    @test isequal(table.r, [1, 1, 2, 2, 1, 1, 2, 2, missing, missing])
    @test all(table.volatility[1:8] .> 0.0)

    # the SPY rows hold the committed SPY statistics, with no factor and no measure of a run
    spyfacts = CSV.read(joinpath(@__DIR__, "..", "pilots", "results", "spy-facts.csv"), DataFrame)
    for column in names(spyfacts)
        @test isequal(table[9:10, column], spyfacts[!, column])
    end
    for column in ["group", "exit", "mu", "J", "depth", "nu", "q", "kind", "r", "activity", "volatilityfirst",
        "volatilitylast"]
        @test all(ismissing.(table[9:10, column]))
    end
    @test table.q[1:8] == fill(20 / 225, 8)

    # the summary reads the record of the first case at the windows of the run: steps 101 to 300 for the statistics,
    # 101 to 200 for the middle third, and 201 to 300 for the last third
    loaded = loadcase(joinpath(folder, small[1].name))
    price = loaded.record.price
    rates = windowrates(price, 101:300)
    for (k, block) in [(1, 1), (2, 10)]
        expected = factsrow(small[1].name, block, stylizedfacts([rates]; block = block))
        for field in keys(expected)
            @test isequal(table[k, field], expected[field])
        end
    end
    @test table.volatilityfirst[1] == volatility([windowrates(price, 101:200)])
    @test table.volatilitylast[1] == volatility([windowrates(price, 201:300)])
    @test table.activity[1] ≈ mean(loaded.record.buyshare[101:300] .+ loaded.record.sellshare[101:300])
    @test table.activity[2] == table.activity[1]
    @test table.volatilityfirst[2] == table.volatilityfirst[1] && table.volatilitylast[2] == table.volatilitylast[1]

    # the verdict of the smoke run: the SPY row at blocks of 1 step first, then one row per case at blocks of 1 step
    verdict = pilot4verdict(table)
    @test verdict isa DataFrame
    @test nrow(verdict) == 5
    @test names(verdict) == ["name", "group", "exit", "mu", "J", "depth", "nu", "q", "kind", "r", "kurtosis",
        "acfmax", "absacf10", "absacf50", "zeros", "realistic", "volatilityfirst", "volatilitylast", "changing"]
    @test isequal(verdict.q, [missing, 20 / 225, 20 / 225, 20 / 225, 20 / 225])
    @test verdict.name == ["SPY", "baseline-grid-r1", "baseline-grid-r2", "baseline-random-r1", "baseline-random-r2"]
    for column in ["kurtosis", "acfmax", "absacf10", "absacf50", "zeros", "realistic", "volatilityfirst",
        "volatilitylast"]
        @test isequal(verdict[!, column], table[[9, 1, 3, 5, 7], column])
    end
    @test verdict.realistic[1] === true               # the SPY statistics at one-minute growth rates
    @test ismissing(verdict.group[1]) && ismissing(verdict.changing[1])
    for k in 2:5
        middle = verdict.volatilityfirst[k]
        @test verdict.changing[k] === (abs(verdict.volatilitylast[k] - middle) > 0.25 * middle)
    end

    # the growth rates of the baseline market on each graph of the smoke run: both replicates for the statistics, and
    # replicate 1 for the plot over time
    graphs = pilot4baseline(folder, table)
    @test [graph.kind for graph in graphs] == ["grid", "random"]
    price2 = loadcase(joinpath(folder, small[2].name)).record.price
    @test graphs[1].days == [windowrates(price, 101:300), windowrates(price2, 101:300)]
    @test graphs[1].r == 1 && graphs[1].statsteps == 101:300
    @test graphs[1].trace == windowrates(price, 201:220) && graphs[1].tracesteps == 201:220

    # the plots of the smoke run, with the environment variable SPY_ONE_MINUTE_FILE unset by hand and restored at
    # the end: the plots show the market alone and say that the SPY comparison was skipped
    saved = get(ENV, "SPY_ONE_MINUTE_FILE", nothing)
    try
        delete!(ENV, "SPY_ONE_MINUTE_FILE")
        paths = @test_logs (:info, r"SPY comparison was skipped") match_mode = :any pilot4plots(folder, table)
        @test length(paths) == 3
        @test sort(basename.(paths)) == ["pilot4-autocorrelation.png", "pilot4-distribution.png", "pilot4-rates.png"]
        @test all(isfile.(paths))
        @test all(dirname.(paths) .== joinpath(folder, "figs"))
        skipped = @test_logs (:info, r"SPY comparison was skipped") match_mode = :any pilot4spydays()
        @test isempty(skipped)

        # a variable that names no file also skips the SPY comparison
        ENV["SPY_ONE_MINUTE_FILE"] = joinpath(mktempdir(), "none.jld2")
        skipped = @test_logs (:info, r"SPY comparison was skipped") match_mode = :any pilot4spydays()
        @test isempty(skipped)

        # made-up one-minute bars of three trading days stand in for the SPY file: the plots draw SPY beside the
        # market
        stamps = DateTime[]
        for (day, bars) in [(2, 390), (3, 390), (6, 210)]
            for k in 0:(bars - 1)
                push!(stamps, DateTime(2025, 1, day, 9, 30) + Minute(k))
            end
        end
        spypath = joinpath(mktempdir(), "bars.jld2")
        jldsave(spypath; dataset = DataFrame(timestamp = stamps, close = 100.0 .+ rand(Xoshiro(3), length(stamps))))
        ENV["SPY_ONE_MINUTE_FILE"] = spypath
        @test pilot4spydays() == spydays(spypath)
        spypaths = pilot4plots(folder, table)
        @test length(spypaths) == 3
        @test all(isfile.(spypaths))
    finally
        if (saved === nothing)
            delete!(ENV, "SPY_ONE_MINUTE_FILE")
        else
            ENV["SPY_ONE_MINUTE_FILE"] = saved
        end
    end

    # the helpers of the plots
    @test pilot4graphwords("grid") == "grid graph"
    @test pilot4graphwords("random") == "random graph"
    @test pilot4graphwords("preferential") == "preferential-attachment graph"
    @test pilot4graphwords("smallworld") == "small-world graph"
    trace = pilot4spytrace([[1.0, 2.0, 3.0], [4.0, 5.0], [6.0, 7.0, 8.0]], 6)
    @test trace.rates == [1.0, 2.0, 3.0, 4.0, 5.0, 6.0] && trace.starts == [4, 6]
    trace = pilot4spytrace([[1.0, 2.0], Float64[], [3.0]], 10)
    @test trace.rates == [1.0, 2.0, 3.0] && trace.starts == [3]
    density = pilot4density([0.0, 0.1, 0.6, -1.2], 0.5)
    @test density.centers == [-1.0, 0.0, 0.5] && density.densities == [0.5, 1.0, 0.5]
    @test isempty(pilot4density(Float64[], 0.5).centers)
    @test pilot4standardized([[1.0, 3.0], [1.0, 3.0]]) == [-1.0, 1.0, -1.0, 1.0]
    @test isempty(pilot4standardized([[2.0, 2.0]]))   # a price that does not change has no volatility
    nograph = NamedTuple[]
    nospy = Vector{Vector{Float64}}()
    @test pilot4ratesplot(nograph, nospy, joinpath(mktempdir(), "none.png")) == false
    @test pilot4distributionplot(nograph, nospy, joinpath(mktempdir(), "none.png")) == false
    @test pilot4acfplot(nograph, nospy, joinpath(mktempdir(), "none.png")) == false

    # a saved case built by hand, with one phase of 300 steps: the statistics use steps 101 to 300, the middle third
    # is steps 101 to 200, and the last third is steps 201 to 300; the price swings before step 101, the growth rate
    # of step 101 is large, and the last third is three times as volatile as the middle third, so that a window
    # shifted by one step gives other values
    hand = small[1]
    handrates = 0.01 .* randn(Xoshiro(7), 200)        # the growth rates of steps 101 to 300, in order
    handrates[1] = 0.08                               # step 101, the first step of the window
    handrates[41:60] .= 0.0                           # steps 141 to 160: the price does not change
    handrates[101:200] .*= 3.0                        # steps 201 to 300
    handprice = zeros(300)
    for k in 1:99
        handprice[k] = 100.0 + 40.0 * sin(k)          # large swings before the window
    end
    handprice[100] = 100.0
    for k in 101:300
        handprice[k] = handprice[k - 1] * exp(handrates[k - 100])
    end
    buyshare = fill(0.5, 300)
    sellshare = fill(0.4, 300)                        # steps 1 to 100: Buy share plus Sell share 0.9
    buyshare[101:300] .= 0.2
    sellshare[101:300] .= 0.1                         # steps 102 to 300: 0.3
    buyshare[101] = 0.6                               # step 101: 0.7, so the mean over steps 101 to 300 is 0.302
    record = DataFrame(step = collect(1:300), price = handprice, buyshare = buyshare, sellshare = sellshare,
        buys = zeros(Int64, 300), sells = zeros(Int64, 300), matched = zeros(Int64, 300), dealer = zeros(Int64, 300),
        filled = zeros(Int64, 300), canceled = zeros(Int64, 300), rejected = zeros(Int64, 300),
        buyqueue = zeros(Int64, 300), sellqueue = zeros(Int64, 300), left = zeros(Int64, 300),
        canbuy = fill(0.5, 300), cansell = fill(0.5, 300), pricesensitive = fill(20, 300),
        panicsocial = zeros(Int64, 300), meansignal = zeros(300), meanslope = zeros(300),
        meanholdshare = fill(1 / 3, 300))
    bins = DataFrame(step = [100, 200, 300], sell4 = zeros(3), sell3 = zeros(3), sell2 = zeros(3), sell1 = zeros(3),
        zero = fill(0.5, 3), buy1 = fill(0.5, 3), buy2 = zeros(3), buy3 = zeros(3), buy4 = zeros(3),
        nonzero = fill(0.5, 3))
    leavers = DataFrame(step = Int64[], seat = Int64[], age = Int64[], pricesensitive = Bool[], meansignal = Float64[],
        slope = Float64[], holdshare = Float64[], rest = Float64[], cash = Float64[], holdings = Int64[])
    result = (record = record, colorcounts = zeros(Int64, 300, 5), snapshots = NamedTuple[], leavers = leavers,
        bins = bins)
    handfolder = mktempdir()
    savecase(joinpath(handfolder, hand.name), hand, result, "handmade")

    # a window shifted by one step gives other statistics, so the checks of the hand-built case catch a wrong window
    handfacts = stylizedfacts([handrates]; block = 1)
    @test isapprox(stylizedfacts([windowrates(handprice, 100:300)]).kurtosis, handfacts.kurtosis) == false
    @test isapprox(stylizedfacts([windowrates(handprice, 102:300)]).kurtosis, handfacts.kurtosis) == false
    @test isapprox(volatility([windowrates(handprice, 102:201)]), volatility([handrates[1:100]])) == false
    @test isapprox(volatility([windowrates(handprice, 200:299)]), volatility([handrates[101:200]])) == false

    # a made-up file of SPY statistics in a temporary folder, with the columns of spy-facts.csv
    factspath = joinpath(mktempdir(), "spy-facts.csv")
    madefacts = DataFrame(label = ["SPY", "SPY"], block = [1, 10], n = [1000, 100], volatility = [0.001, 0.003],
        kurtosis = [50.0, 20.0], tail3 = [0.01, 0.02], tail5 = [0.002, 0.004], hill = [3.0, 3.5], zeros = [0.02, 0.0],
        acf1 = [0.01, 0.005], acfmax = [0.02, 0.04], absacf1 = [0.4, 0.38], absacf10 = [0.3, 0.32],
        absacf50 = [0.2, NaN], absacf100 = [0.1, NaN], realistic = [true, false])
    CSV.write(factspath, madefacts)

    # the summary of the hand-built case: the statistics of the hand-made growth rates of steps 101 to 300, at blocks
    # of 1 step and of 10 steps, then the two SPY rows of the made-up file
    handtable = pilot4summary(handfolder, [hand]; spyfacts = factspath)
    @test nrow(handtable) == 4
    @test handtable.name == ["baseline-grid-r1", "baseline-grid-r1", "SPY", "SPY"]
    @test handtable.label == handtable.name
    @test handtable.block == [1, 10, 1, 10]
    @test handtable.group[1] == "baseline" && handtable.exit[1] == "empty" && handtable.mu[1] == 0.0
    @test handtable.J[1] == 0.0 && handtable.depth[1] == 5.0 && handtable.nu[1] == 0.01
    @test handtable.q[1] == 20 / 225 && handtable.kind[1] == "grid" && handtable.r[1] == 1
    for (k, block) in [(1, 1), (2, 10)]
        expected = stylizedfacts([handrates]; block = block)
        @test handtable.n[k] == expected.n
        for field in [:volatility, :kurtosis, :tail3, :tail5, :hill, :zeros, :acf1, :acfmax, :absacf1, :absacf10,
            :absacf50, :absacf100]
            if (isnan(expected[field]) == true)
                @test isnan(handtable[k, field])
            else
                @test handtable[k, field] ≈ expected[field]
            end
        end
        @test handtable.realistic[k] == isrealistic(expected)
    end
    @test handtable.n[1:2] == [200, 20]
    @test handtable.zeros[1] == 0.1                   # 20 of the 200 steps of the window
    @test handtable.activity[1] ≈ 0.302
    @test handtable.volatilityfirst[1] ≈ volatility([handrates[1:100]])
    @test handtable.volatilitylast[1] ≈ volatility([handrates[101:200]])
    for column in names(madefacts)
        @test isequal(handtable[3:4, column], madefacts[!, column])
    end
    for column in ["group", "exit", "mu", "J", "depth", "nu", "q", "kind", "r", "activity", "volatilityfirst",
        "volatilitylast"]
        @test all(ismissing.(handtable[3:4, column]))
    end

    # a missing file of SPY statistics leaves the SPY rows out without an error
    nofacts = pilot4summary(handfolder, [hand]; spyfacts = joinpath(mktempdir(), "none.csv"))
    @test nrow(nofacts) == 2
    @test isequal(nofacts, handtable[1:2, :])

    # a summary of a case whose saved run has other settings stops with an error
    changedcase = merge(hand, (settings = merge(hand.settings, (hold = 1.0,)),))
    @test_throws ArgumentError pilot4summary(handfolder, [changedcase])

    # the verdict arithmetic on a made-up summary
    made = DataFrame(name = String[], group = Union{Missing, String}[], exit = Union{Missing, String}[],
        mu = Union{Missing, Float64}[], J = Union{Missing, Float64}[], depth = Union{Missing, Float64}[],
        nu = Union{Missing, Float64}[], q = Union{Missing, Float64}[], kind = Union{Missing, String}[],
        r = Union{Missing, Int64}[], label = String[], block = Int64[], kurtosis = Float64[], acfmax = Float64[],
        absacf10 = Float64[], absacf50 = Float64[], zeros = Float64[], realistic = Bool[],
        volatilityfirst = Union{Missing, Float64}[], volatilitylast = Union{Missing, Float64}[])

    # the grid, replicate 1: realistic, and the volatility of the last third exactly a quarter above the middle third
    push!(made, ("baseline-grid-r1", "baseline", "empty", 0.0, 0.0, 5.0, 0.01, 20 / 225, "grid", 1, "baseline-grid-r1",
        1, 5.0, 0.01, 0.2, 0.1, 0.02, true, 0.5, 0.625))
    push!(made, ("baseline-grid-r1", "baseline", "empty", 0.0, 0.0, 5.0, 0.01, 20 / 225, "grid", 1, "baseline-grid-r1",
        10, 3.0, 0.03, 0.1, NaN, 0.0, false, 0.5, 0.625))

    # the grid, replicate 2: too many steps without a price change, and the last third exactly a quarter below
    push!(made, ("baseline-grid-r2", "baseline", "empty", 0.0, 0.0, 5.0, 0.01, 20 / 225, "grid", 2, "baseline-grid-r2",
        1, 4.0, 0.01, 0.2, 0.1, 0.3, false, 0.5, 0.375))
    push!(made, ("baseline-grid-r2", "baseline", "empty", 0.0, 0.0, 5.0, 0.01, 20 / 225, "grid", 2, "baseline-grid-r2",
        10, 2.0, 0.02, 0.1, NaN, 0.1, false, 0.5, 0.375))

    # a scan case with no price-sensitive player, whose last third lies more than a quarter above the middle third
    push!(made, ("scan-q0-preferential-r1", "scan", "empty", 0.0, 0.0, 5.0, 0.01, 0.0, "preferential", 1,
        "scan-q0-preferential-r1", 1, 0.5, 0.2, 0.01, -0.01, 0.05, false, 0.5, 0.6875))

    # a scan case whose price does not change: NaN statistics, and a last third more than a quarter below
    push!(made, ("scan-closed-preferential-r1", "scan", "closed", 0.0, 0.0, 5.0, 0.01, 20 / 225, "preferential", 1,
        "scan-closed-preferential-r1", 1, NaN, NaN, NaN, NaN, 1.0, false, 0.5, 0.3125))

    # the two SPY rows, with no factor and no volatility of a third of a run
    push!(made, ("SPY", missing, missing, missing, missing, missing, missing, missing, missing, missing, "SPY", 1,
        162.5, 0.0148, 0.344, 0.281, 0.0154, true, missing, missing))
    push!(made, ("SPY", missing, missing, missing, missing, missing, missing, missing, missing, missing, "SPY", 10,
        59.4, 0.0465, 0.325, NaN, 0.0, false, missing, missing))

    v = pilot4verdict(made)
    @test nrow(v) == 5
    @test v.name == ["SPY", "baseline-grid-r1", "baseline-grid-r2", "scan-q0-preferential-r1",
        "scan-closed-preferential-r1"]

    # the SPY row first, with the five numbers at blocks of 1 minute
    @test v.kurtosis[1] == 162.5 && v.acfmax[1] == 0.0148 && v.absacf10[1] == 0.344 && v.absacf50[1] == 0.281
    @test v.zeros[1] == 0.0154 && v.realistic[1] === true
    @test ismissing(v.group[1]) && ismissing(v.q[1]) && ismissing(v.kind[1]) && ismissing(v.r[1])
    @test ismissing(v.volatilityfirst[1]) && ismissing(v.volatilitylast[1]) && ismissing(v.changing[1])

    # the rows of the cases at blocks of 1 step, with their factors
    @test v.kurtosis[2:4] == [5.0, 4.0, 0.5] && isnan(v.kurtosis[5])
    @test v.acfmax[2:4] == [0.01, 0.01, 0.2] && v.absacf10[2:4] == [0.2, 0.2, 0.01]
    @test v.absacf50[2:4] == [0.1, 0.1, -0.01] && v.zeros[2:5] == [0.02, 0.3, 0.05, 1.0]
    @test v.realistic[2:5] == [true, false, false, false]
    @test v.group[2:5] == ["baseline", "baseline", "scan", "scan"] && v.r[2:5] == [1, 2, 1, 1]
    @test v.q[2:5] == [20 / 225, 20 / 225, 0.0, 20 / 225]
    @test v.exit[5] == "closed" && v.kind[4] == "preferential"

    # a change of exactly a quarter is not a change; a change of more than a quarter, up or down, is
    @test v.changing[2:5] == [false, false, true, true]
    @test v.volatilityfirst[2] == 0.5 && v.volatilitylast[2] == 0.625

    # a summary with no SPY row gives a verdict with no SPY row
    v0 = pilot4verdict(made[1:6, :])
    @test v0.name == ["baseline-grid-r1", "baseline-grid-r2", "scan-q0-preferential-r1", "scan-closed-preferential-r1"]
    @test isequal(v0, v[2:5, :])

    # the same verdict from the made-up summary read back from a CSV file
    csvpath = joinpath(mktempdir(), "made.csv")
    CSV.write(csvpath, made)
    @test isequal(pilot4verdict(CSV.read(csvpath, DataFrame)), v)

    # two rows with the same name and block length are rejected
    @test_throws ArgumentError pilot4verdict(vcat(made, made[1:1, :]))
end
