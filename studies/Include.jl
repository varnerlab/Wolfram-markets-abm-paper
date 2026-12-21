# ------------------------------------------------------------------------------------------------ #
# Include.jl
#
# Loads the packages and the files of the study code. The scripts and the tests of the studies
# include this file after they activate the project folder `studies/`, for example with the
# command-line flag `--project=studies`. The Plots package is loaded only by the pilot scripts.
# ------------------------------------------------------------------------------------------------ #

using SocialGraphMarkets
using DataFrames
using CSV
using JLD2
using Statistics
using TOML
using Dates
using Random

include(joinpath(@__DIR__, "src", "Settings.jl"))
include(joinpath(@__DIR__, "src", "Measures.jl"))
include(joinpath(@__DIR__, "src", "Runs.jl"))
include(joinpath(@__DIR__, "src", "Pilots.jl"))

# The two-exchange pilot shares one broker across two local markets.
include(joinpath(@__DIR__, "src", "Routing.jl"))
