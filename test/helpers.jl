function smallmarket(; N = 1024, kind = PreferentialSocialGraph(), seed = 1, exitrule = NoExit(), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225), rounding = RoundHalfTowardZero(),
    colors = 5, bins = 9, maxstep = 1, reading = ReadIntentions(), fill = FillAtAnyPrice(), news = 0.01, windows = (10.0, 40.0), bands = (1.0, 2.0),
    patience = 5, limit_per_trader = 10 / 225)
    graph = build(MySocialGraphModel, (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = seed))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N, limit_per_trader = limit_per_trader))
    return build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = build(MyEntryMixModel, merge((colors = colors, bins = bins, maxstep = maxstep), mix)), colors = colors, bins = bins,
        maxstep = maxstep, news = news, patience = patience, activity = 0.1, windows = windows, bands = bands, cash = 1000.0, holdings = 10, exitrule = exitrule, rounding = rounding,
        reading = reading, fill = fill, seed = seed))
end

# the message of the error that a call throws, or "" when the call throws nothing -
function errormessage(f)
    try
        f()
    catch err
        return sprint(showerror, err)
    end
    return ""
end

# the record without its column panicsocial, which a run with a panic group fills in every step -
nopanicsocial(record) = record[:, filter(!=("panicsocial"), names(record))]

# the five reference cases: each has a name, the keywords of smallmarket(...), the number of steps, and the keywords of simulate(...).
# The fifth case has a dealer that fills one order per step, so orders wait in a queue, and the orders that wait patience steps are canceled -
function referencecases()
    cases = []
    push!(cases, (name = "preferential-empty", market = (kind = PreferentialSocialGraph(), seed = 1, exitrule = ExitWhenEmpty()), steps = 400, run = (snapshots = [400],)))
    push!(cases, (name = "grid-turnover", market = (kind = GridSocialGraph(), seed = 2, exitrule = RandomTurnover(0.01), rounding = RoundHalfDown(),
        mix = (lean = -0.2, conformity = 2.0, hold = 0.5, pricesensitive = 20 / 225)), steps = 400, run = (snapshots = [200, 400],)))
    push!(cases, (name = "smallworld-panic", market = (kind = SmallWorldSocialGraph(), seed = 3, exitrule = NoExit(), colors = 7), steps = 400,
        run = (panicgroup = collect(1:20), panicsteps = 101:120, snapshots = [400])))
    push!(cases, (name = "random-three-colors", market = (kind = RandomSocialGraph(), seed = 4, exitrule = ExitWhenEmpty(), colors = 3,
        mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)), steps = 400, run = (snapshots = [400],)))
    push!(cases, (name = "preferential-canceled", market = (kind = PreferentialSocialGraph(), seed = 5, exitrule = ExitWhenEmpty(), colors = 3, news = 0.5,
        patience = 5, limit_per_trader = 1 / 1024, mix = (lean = 0.0, conformity = 3.0, hold = 0.0, pricesensitive = 20 / 225)), steps = 400,
        run = (snapshots = [200, 400],)))
    return cases
end

# build the market of a reference case, run it, and return the run -
referencerun(case) = simulate(smallmarket(; case.market...), case.steps; case.run...)
