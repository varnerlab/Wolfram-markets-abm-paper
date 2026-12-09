using SocialGraphMarkets, Test, Random

@testset "SocialGraphMarkets" begin
    include("test_queues.jl")
    include("test_rules.jl")
    include("test_policy.jl")
    include("test_graphs.jl")
end
