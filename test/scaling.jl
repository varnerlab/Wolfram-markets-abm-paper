# ------------------------------------------------------------------------------------------------ #
# scaling.jl
#
# Times a step of the market at the market sizes of the paper, and checks that the time of a step
# grows in proportion to the number of traders. Run from the repository root with
#
#   julia --project=. --startup-file=no test/scaling.jl
#
# For each of the four kinds of social graph, and for 64^2, 128^2, and 256^2 traders, the script
# builds an open market with the L16a settings, runs 200 steps to warm up, and times three runs of
# 200 more steps, keeping the fastest. It then warms up and times one 512^2 market of the
# preferential-attachment graph in the same way. The script prints a table and exits with status 1
# when a check fails.
#
# Functions:
#
#   buildgraph(kind, N)                      builds the social graph and returns it with its build time
#   buildmarket(graph, N)                    builds the open market with the L16a settings
#   secondsperstep(market, steps, repeats)   the seconds per step of the fastest of several timed runs
#   main()                                   runs the timings and the checks, prints the table
# ------------------------------------------------------------------------------------------------ #

using SocialGraphMarkets

"""
    buildgraph(kind, N::Int64) -> NamedTuple

Build the social graph of `N` traders of the given kind, and time the build.

### Arguments
- `kind`: the kind of social graph, for example `GridSocialGraph()`.
- `N::Int64`: the number of traders.

### Returns
- `NamedTuple`: the fields `graph`, the `MySocialGraphModel`, and `seconds`, the seconds that the build took.

### Example
```julia
result = buildgraph(GridSocialGraph(), 4096);
result.seconds   # the seconds to build the graph
```
"""
function buildgraph(kind, N::Int64)::NamedTuple

    # build the graph and time the build -
    graph = nothing
    seconds = @elapsed begin
        graph = build(MySocialGraphModel, (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    end

    # return the graph and its build time -
    return (graph = graph, seconds = seconds)
end

"""
    buildmarket(graph::MySocialGraphModel, N::Int64) -> MySocialMarketModel

Build the open market on the social graph with the L16a settings: a dealer with price `100.0` and depth `5.0`,
five colors, nine bins, the largest step `1`, price-sensitive entry chance `20 / 225`, and players who leave when
their cash and shares run out.

### Arguments
- `graph::MySocialGraphModel`: the social graph.
- `N::Int64`: the number of traders, which equals the number of seats of the graph.

### Returns
- `MySocialMarketModel`: the market, with seed `1`.

### Example
```julia
result = buildgraph(GridSocialGraph(), 4096);
market = buildmarket(result.graph, 4096);
```
"""
function buildmarket(graph::MySocialGraphModel, N::Int64)::MySocialMarketModel

    # the entry mix: uniform entry, with the lean, the conformity, and the Hold preference at 0, and the price-sensitive chance -
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225))

    # the dealer, with a limit per trader that scales with the number of traders -
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N, limit_per_trader = 10 / 225))

    # the market -
    return build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5,
        activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = ExitWhenEmpty(),
        rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1))
end

"""
    secondsperstep(market::MySocialMarketModel, steps::Int64, repeats::Int64) -> Float64

Time `repeats` calls of `simulate(market, steps)` on the same market, each continuing the run of the call before,
after one untimed call that warms up the market and compiles the code. Return the time of the fastest call
divided by `steps`.

### Arguments
- `market::MySocialMarketModel`: the market; the function runs it forward.
- `steps::Int64`: the number of steps of each call.
- `repeats::Int64`: the number of timed calls.

### Returns
- `Float64`: the seconds per step of the fastest timed call.

### Example
```julia
result = buildgraph(GridSocialGraph(), 4096);
market = buildmarket(result.graph, 4096);
secondsperstep(market, 200, 3)
```
"""
function secondsperstep(market::MySocialMarketModel, steps::Int64, repeats::Int64)::Float64

    # warm up the market and compile the code, untimed -
    simulate(market, steps)

    # time each call and keep the fastest -
    best = Inf
    for r in 1:repeats
        seconds = @elapsed simulate(market, steps)
        if (seconds < best)
            best = seconds
        end
    end

    # seconds per step -
    return best / steps
end

"""
    main() -> Nothing

Run the timings, print the table, and run the checks. The function exits the process with status `1` when a check fails.

### Arguments
- none.

### Returns
- `Nothing`.

### Example
```julia
main()
```
"""
function main()::Nothing

    # initialize -
    kinds = [("grid", GridSocialGraph()), ("random", RandomSocialGraph()), ("preferential", PreferentialSocialGraph()), ("small-world", SmallWorldSocialGraph())]
    sides = [64, 128, 256]
    failed = false
    small = Dict{String, Float64}() # seconds per step at 64^2 for each kind
    large = Dict{String, Float64}() # seconds per step at 256^2 for each kind

    # the table header -
    println("Seconds per step of the market (fastest of 3 runs of 200 steps after 200 warm-up steps, one thread)")
    println(rpad("graph", 14), lpad("traders", 9), lpad("build (s)", 12), lpad("s / step", 14), lpad("s / step / trader", 20))

    # one row for each kind of graph and each size -
    for (name, kind) in kinds
        for side in sides
            N = side * side
            built = buildgraph(kind, N)
            market = buildmarket(built.graph, N)
            perstep = secondsperstep(market, 200, 3)
            println(rpad(name, 14), lpad(string(N), 9), lpad(string(round(built.seconds, sigdigits = 3)), 12),
                lpad(string(round(perstep, sigdigits = 4)), 14), lpad(string(round(perstep / N, sigdigits = 4)), 20))
            if (side == 64)
                small[name] = perstep
            end
            if (side == 256)
                large[name] = perstep
            end
        end
    end

    # the check that the time of a step grows in proportion to the number of traders -
    println()
    println("Ratio of the seconds per step at 256^2 to the seconds per step at 64^2 (16 is proportional; the check needs less than 32)")
    println(rpad("graph", 14), lpad("ratio", 10), lpad("proportional", 14), lpad("check", 8))
    for (name, kind) in kinds
        ratio = large[name] / small[name]
        verdict = "PASS"
        if (ratio >= 32.0)
            verdict = "FAIL"
            failed = true
        end
        println(rpad(name, 14), lpad(string(round(ratio, sigdigits = 3)), 10), lpad("16", 14), lpad(verdict, 8))
    end

    # the 512^2 market of the preferential-attachment graph, warmed up and timed like the other rows; the check
    # is that it runs without an error -
    println()
    println("The 512^2 market (fastest of 3 runs of 200 steps after 200 warm-up steps, one thread)")
    println(rpad("graph", 14), lpad("traders", 9), lpad("build (s)", 12), lpad("s / step", 14), lpad("s / step / trader", 20), lpad("check", 8))
    N = 512 * 512
    built = buildgraph(PreferentialSocialGraph(), N)
    market = buildmarket(built.graph, N)
    verdict = "PASS"
    perstep = 0.0
    try
        perstep = secondsperstep(market, 200, 3)
    catch err
        verdict = "FAIL"
        failed = true
        println("error: ", err)
    end
    println(rpad("preferential", 14), lpad(string(N), 9), lpad(string(round(built.seconds, sigdigits = 3)), 12),
        lpad(string(round(perstep, sigdigits = 4)), 14), lpad(string(round(perstep / N, sigdigits = 4)), 20), lpad(verdict, 8))

    # exit with status 1 if a check failed -
    if (failed)
        println("RESULT: FAIL")
        exit(1)
    end
    println("RESULT: PASS")
    return nothing
end

main()
