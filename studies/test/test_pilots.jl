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
