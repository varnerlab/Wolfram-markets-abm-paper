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
