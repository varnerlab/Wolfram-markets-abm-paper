const KINDS = (GridSocialGraph(), RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph())
settings(kind; N = 4096, seed = 1, mean_followed = 4) = (kind = kind, number_of_traders = N, mean_followed = mean_followed, attention = (0.5, 1.0), rewire = 0.1, seed = seed)

@testset "graphs" begin
    for kind in KINDS
        graph = build(MySocialGraphModel, settings(kind))
        @test length(graph.followed) == 4096
        for i in 1:4096
            @test !(i in graph.followed[i])                              # no trader follows itself
            @test allunique(graph.followed[i])                           # no repeats
            @test length(graph.attention[i]) == length(graph.followed[i])
            @test all(w -> 0.5 <= w <= 1.0, graph.attention[i])
        end
        @test build(MySocialGraphModel, settings(kind)).followed == graph.followed          # a seed repeats
        @test sum(followercounts(graph)) == sum(length, graph.followed)
    end
    grid = build(MySocialGraphModel, settings(GridSocialGraph()))
    @test all(f -> length(f) == 4, grid.followed)
    @test all(==(4), followercounts(grid))
    @test sort(grid.followed[1]) == [2, 64, 65, 4033]                    # right, left (wrapped), down, up (wrapped)
    random = build(MySocialGraphModel, settings(RandomSocialGraph()))
    preferential = build(MySocialGraphModel, settings(PreferentialSocialGraph()))
    @test 3.8 < sum(length, random.followed) / 4096 < 4.3
    @test maximum(followercounts(preferential)) > 10 * maximum(followercounts(random))
    @test count(isempty, preferential.followed) == 1                     # the first trader to join
    hubs = mostfollowed(preferential, 40)
    counts = followercounts(preferential)
    @test issorted(counts[hubs], rev = true)
    @test minimum(counts[hubs]) >= maximum(counts[mostfollowed(preferential, 40; skip = 40)])
    @test_throws ArgumentError build(MySocialGraphModel, settings(GridSocialGraph(); N = 4000))
end

@testset "small world where every trader follows every other trader" begin
    graph = build(MySocialGraphModel, (kind = SmallWorldSocialGraph(), number_of_traders = 9, mean_followed = 8, attention = (0.5, 1.0), rewire = 0.5, seed = 1))
    for i in 1:9
        @test sort(graph.followed[i]) == [j for j in 1:9 if j != i]      # the 8 other traders, no repeats, no self-follow
    end
end

@testset "mean_followed is checked" begin
    for kind in (RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph())
        for bad in (0, -3, 0.5, 1024, NaN)
            @test_throws ArgumentError build(MySocialGraphModel, settings(kind; N = 1024, mean_followed = bad))
        end
        @test occursin("1024", errormessage(() -> build(MySocialGraphModel, settings(kind; N = 1024, mean_followed = 1024))))
        @test all(f -> length(f) <= 1023, build(MySocialGraphModel, settings(kind; N = 1024, mean_followed = 1)).followed)
    end
    for kind in (RandomSocialGraph(), PreferentialSocialGraph())
        @test_throws ArgumentError build(MySocialGraphModel, settings(kind; N = 1024, mean_followed = 701))   # _poisson needs a mean of at most 700
        graph = build(MySocialGraphModel, settings(kind; N = 1024, mean_followed = 4.5))                   # a Poisson mean need not be whole
        @test 4.0 < sum(length, graph.followed) / 1024 < 5.0
    end
    @test_throws ArgumentError build(MySocialGraphModel, settings(SmallWorldSocialGraph(); N = 1024, mean_followed = 4.5))
    @test all(f -> length(f) == 4, build(MySocialGraphModel, settings(SmallWorldSocialGraph(); N = 1024, mean_followed = 4.0)).followed)
end

@testset "ties in the ranking by followers" begin
    grid = build(MySocialGraphModel, settings(GridSocialGraph()))
    @test mostfollowed(grid, 40) == collect(1:40)                       # every trader has 4 followers: ties by trader number
    spread = mostfollowed(grid, 40; seed = 1)
    @test spread != collect(1:40) && allunique(spread)
    @test mostfollowed(grid, 40; seed = 1) == spread && mostfollowed(grid, 40; seed = 2) != spread
    @test mostfollowed(grid, 40; skip = 40, seed = 1) == mostfollowed(grid, 80; seed = 1)[41:80]
    preferential = build(MySocialGraphModel, settings(PreferentialSocialGraph()))
    counts = followercounts(preferential)
    for (number, skip) in ((40, 0), (655, 2000))
        seeded = mostfollowed(preferential, number; skip = skip, seed = 3)
        @test sort(counts[seeded]) == sort(counts[mostfollowed(preferential, number; skip = skip)])
        @test issorted(counts[seeded], rev = true)
    end
end
