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

@testset "attention and rewire reject NaN, Inf, and -Inf" begin
    for kind in KINDS
        for attention in ((NaN, 1.0), (0.5, NaN), (-Inf, 1.0), (0.5, Inf), (-0.1, 1.0), (0.5, 1.5), (0.8, 0.5))
            @test_throws ArgumentError build(MySocialGraphModel, merge(settings(kind; N = 256), (attention = attention,)))
        end
        @test occursin("NaN", errormessage(() -> build(MySocialGraphModel, merge(settings(kind; N = 256), (attention = (NaN, 1.0),)))))
        @test all(w -> w == 0.0, reduce(vcat, build(MySocialGraphModel, merge(settings(kind; N = 256), (attention = (0.0, 0.0),))).attention))
    end
    for bad in (NaN, Inf, -Inf, -0.1, 1.5)
        @test_throws ArgumentError build(MySocialGraphModel, merge(settings(SmallWorldSocialGraph(); N = 256), (rewire = bad,)))
    end
    @test occursin("NaN", errormessage(() -> build(MySocialGraphModel, merge(settings(SmallWorldSocialGraph(); N = 256), (rewire = NaN,)))))
    @test length(build(MySocialGraphModel, merge(settings(SmallWorldSocialGraph(); N = 256), (rewire = 1.0,))).followed) == 256
end

@testset "ties in the ranking by followers are broken at random" begin
    grid = build(MySocialGraphModel, settings(GridSocialGraph()))
    spread = mostfollowed(grid, 40)                                     # every trader has 4 followers: every rank is a tie
    @test spread != collect(1:40) && allunique(spread) && all(i -> 1 <= i <= 4096, spread)
    @test mostfollowed(grid, 40; seed = 1) == spread                    # the default seed is 1
    @test mostfollowed(grid, 40) == spread && mostfollowed(grid, 40; seed = 2) != spread
    for (number, skip, seed) in ((40, 40, 1), (0, 10, 2), (7, 4089, 3))
        @test mostfollowed(grid, number; skip = skip, seed = seed) == mostfollowed(grid, number + skip; seed = seed)[(skip + 1):end]
    end
    @test_throws ArgumentError mostfollowed(grid, 40; skip = 4057)
    @test_throws ArgumentError mostfollowed(grid, -1)
    preferential = build(MySocialGraphModel, settings(PreferentialSocialGraph()))
    counts = followercounts(preferential)
    for seed in (1, 3)
        @test counts[mostfollowed(preferential, 4096; seed = seed)] == sort(counts, rev = true)   # the seed changes only the order within a tie
    end
    @test mostfollowed(preferential, 4096; seed = 1) != mostfollowed(preferential, 4096; seed = 3)
    for (number, skip) in ((40, 0), (655, 2000))
        @test sort(counts[mostfollowed(preferential, number; skip = skip, seed = 3)]) == sort(counts[mostfollowed(preferential, number; skip = skip)])
    end
end

@testset "the links into a group" begin
    hand = MySocialGraphModel()                                          # 4 traders, built by hand
    hand.kind = RandomSocialGraph()
    hand.followed = [[2, 3], [3], [1, 2], [3]]                           # followers: trader 1 has 1, trader 2 has 2, trader 3 has 3, trader 4 has 0
    hand.attention = [[1.0, 1.0], [1.0], [1.0, 1.0], [1.0]]
    @test followercounts(hand) == [1, 2, 3, 0]
    @test groupfollowers(hand, [2, 3]) == (total = 5, outside = 3)       # into 2: from 1 and 3; into 3: from 1, 2, and 4
    @test groupfollowers(hand, [3, 2, 3]) == (total = 5, outside = 3)    # a trader listed twice counts once
    @test groupfollowers(hand, 1:4) == (total = 6, outside = 0)
    @test groupfollowers(hand, [4]) == (total = 0, outside = 0) && groupfollowers(hand, Int64[]) == (total = 0, outside = 0)
    @test groupfollowers(hand, [1]) == (total = 1, outside = 1)
    @test groupfollowers(hand, [1, 2]) == (total = 3, outside = 2)       # the link from 1 to 2 comes from a member
    @test_throws ArgumentError groupfollowers(hand, [0, 1])
    @test_throws ArgumentError groupfollowers(hand, [5])
    @test groupfollowers(hand, [2, 3]).total isa Int64 && groupfollowers(hand, [2, 3]).outside isa Int64
    grid = build(MySocialGraphModel, settings(GridSocialGraph()))
    block = groupfollowers(grid, 1:41)                                   # 41 neighboring seats in the first row of the grid
    @test block.total == 164 && block.outside < 164
    @test block == (total = 164, outside = 84)                           # 40 links to the right and 40 to the left stay inside the block
    spread = groupfollowers(grid, mostfollowed(grid, 41))
    @test spread.total == 164 && spread.outside > block.outside
    preferential = build(MySocialGraphModel, settings(PreferentialSocialGraph()))
    hubs = mostfollowed(preferential, 41)
    @test groupfollowers(preferential, hubs).total == sum(followercounts(preferential)[hubs])
end
