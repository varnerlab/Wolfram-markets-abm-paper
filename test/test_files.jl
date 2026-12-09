function samerun(a, b)
    ok = a.record == b.record && a.leavers == b.leavers && a.colorcounts == b.colorcounts
    ok = ok && eltype.(eachcol(a.record)) == eltype.(eachcol(b.record)) && eltype.(eachcol(a.leavers)) == eltype.(eachcol(b.leavers))
    ok = ok && propertynames(a) == propertynames(b) && length(a.snapshots) == length(b.snapshots)
    for k in eachindex(a.snapshots)
        for name in propertynames(a.snapshots[k])
            ok = ok && getproperty(a.snapshots[k], name) == getproperty(b.snapshots[k], name)
            ok = ok && typeof(getproperty(a.snapshots[k], name)) == typeof(getproperty(b.snapshots[k], name))
        end
    end
    return ok
end

@testset "save and load a run" begin
    mktempdir() do dir
        open_run = simulate(smallmarket(exitrule = RandomTurnover(0.01)), 200; snapshots = [100, 200])
        @test size(open_run.leavers, 1) > 0
        folder = joinpath(dir, "a", "run1")
        @test saverun(folder, open_run) == folder
        @test sort(readdir(folder)) == ["leavers.csv", "record.csv", "snapshots.jld2"]
        loaded = loadrun(folder)
        @test samerun(open_run, loaded)
        saverun(folder, open_run)                                   # overwrites
        @test samerun(open_run, loadrun(folder))

        closed_run = simulate(smallmarket(), 200; snapshots = [200])
        @test size(closed_run.leavers) == (0, 10)
        saverun(joinpath(dir, "closed"), closed_run)
        closed = loadrun(joinpath(dir, "closed"))
        @test samerun(closed_run, closed) && size(closed.leavers) == (0, 10)

        none = simulate(smallmarket(), 5)
        saverun(joinpath(dir, "none"), none)
        @test samerun(none, loadrun(joinpath(dir, "none")))

        @test_throws ArgumentError loadrun(joinpath(dir, "missing"))
        rm(joinpath(folder, "leavers.csv"))
        @test_throws ArgumentError loadrun(folder)
    end
end

@testset "save and load a graph" begin
    mktempdir() do dir
        for kind in [GridSocialGraph(), RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph()]
            graph = build(MySocialGraphModel, (kind = kind, number_of_traders = 256, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 3))
            path = joinpath(dir, "sub", "graph.jld2")
            @test savegraph(path, graph) == path
            loaded = loadgraph(path)
            @test loaded.followed == graph.followed && loaded.attention == graph.attention && typeof(loaded.kind) == typeof(kind)
        end
        @test_throws ArgumentError loadgraph(joinpath(dir, "none.jld2"))
        bad = SocialGraphMarkets.JLD2.jldopen(joinpath(dir, "bad.jld2"), "w")
        bad["kind"] = "Nope"
        bad["followed"] = [[1]]
        bad["attention"] = [[1.0]]
        close(bad)
        @test_throws ArgumentError loadgraph(joinpath(dir, "bad.jld2"))
    end
end
