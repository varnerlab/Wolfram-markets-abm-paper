function smallmarket(; N = 1024, kind = PreferentialSocialGraph(), seed = 1, exitrule = NoExit(), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225), rounding = RoundHalfTowardZero())
    graph = build(MySocialGraphModel, (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = seed))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N, limit_per_trader = 10 / 225))
    return build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = build(MyEntryMixModel, merge((colors = 5,), mix)), colors = 5, news = 0.01, patience = 5,
        activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = exitrule, rounding = rounding, seed = seed))
end
