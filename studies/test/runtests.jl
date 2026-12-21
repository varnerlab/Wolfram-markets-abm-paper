# ------------------------------------------------------------------------------------------------ #
# runtests.jl
#
# Runs the tests of the study code. Run from the repository root with
#
#   julia -t 4 --project=studies --startup-file=no studies/test/runtests.jl
# ------------------------------------------------------------------------------------------------ #

using Test
include(joinpath(@__DIR__, "..", "Include.jl"))

include(joinpath(@__DIR__, "test_settings.jl"))
include(joinpath(@__DIR__, "test_measures.jl"))
include(joinpath(@__DIR__, "test_runs.jl"))
include(joinpath(@__DIR__, "test_spy.jl"))
include(joinpath(@__DIR__, "test_pilothelpers.jl"))
include(joinpath(@__DIR__, "test_pilots.jl"))

# Verify automatic routing, settlement and the lifetime of a trader's single limit order.
include(joinpath(@__DIR__, "test_routing.jl"))

# Check when a visible post-fill decision becomes a new limit order.
include(joinpath(@__DIR__, "test_repeat_order_memory.jl"))

# Verify that follower exposure counts only the sell colors visible in the next step.
include(joinpath(@__DIR__, "test_visible_sellers.jl"))
