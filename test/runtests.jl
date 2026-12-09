using SocialGraphMarkets, Test, Random

@testset "SocialGraphMarkets" begin
    include("test_queues.jl")
    include("test_rules.jl")
end
