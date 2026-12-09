const KINDS = (GridSocialGraph(), RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph())
settings(kind; N = 4096, seed = 1) = (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = seed)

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

@testset "graph build time grows with the number of links" begin
    for kind in KINDS
        build(MySocialGraphModel, settings(kind; N = 4096))              # compile first
        small = minimum(@elapsed(build(MySocialGraphModel, settings(kind; N = 16384))) for _ in 1:3)
        large = minimum(@elapsed(build(MySocialGraphModel, settings(kind; N = 65536))) for _ in 1:3)
        @test large < 12 * small                                         # 4 times the links; 12 leaves room for noise
    end
end

@testset "small world where every trader follows every other trader" begin
    graph = build(MySocialGraphModel, (kind = SmallWorldSocialGraph(), number_of_traders = 9, mean_followed = 8, attention = (0.5, 1.0), rewire = 0.5, seed = 1))
    for i in 1:9
        @test sort(graph.followed[i]) == [j for j in 1:9 if j != i]      # the 8 other traders, no repeats, no self-follow
    end
end
