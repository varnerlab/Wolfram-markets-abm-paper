using SocialGraphMarkets, Test, Random

include("helpers.jl") # smallmarket(...), the small market that the market tests build

@testset "SocialGraphMarkets" begin
    include("test_queues.jl")
    include("test_rules.jl")
    include("test_policy.jl")
    include("test_graphs.jl")
    include("test_market_build.jl")
    include("test_intentions.jl")
    include("test_bins.jl")
    include("test_reading.jl")
    include("test_orders.jl")
    include("test_step.jl")
    include("test_simulate.jl")
    include("test_binshares.jl")
    include("test_budget.jl")
    include("test_files.jl")
    include("test_streams.jl")
    include("test_fill.jl")
    include("test_reference.jl")
end
