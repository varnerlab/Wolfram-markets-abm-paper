# Include.jl — load the simulator and the open market for the scripts in this folder.
# Paths are relative to this file, so a script runs from any working directory.
const _PATH_TO_OPEN_MARKET = @__DIR__;
const _PATH_TO_SRC = joinpath(_PATH_TO_OPEN_MARKET, "..", "src");

using Random # random number generators of the open market
using Statistics # means and standard deviations of the summaries
using DataFrames # summary tables
using CSV # summary files
using SHA # hashes of price and intention histories
using Dates # time stamps in the run log

# The simulator: types, builders, rules, measures, and the simulation loop -
include(joinpath(_PATH_TO_SRC, "Types.jl"));
include(joinpath(_PATH_TO_SRC, "Factory.jl"));
include(joinpath(_PATH_TO_SRC, "Wolfram.jl"));
include(joinpath(_PATH_TO_SRC, "Compute.jl"));
include(joinpath(_PATH_TO_SRC, "Simulate.jl"));

# The open market, and the helpers that the scripts in this folder share -
include(joinpath(_PATH_TO_SRC, "OpenMarket.jl"));
include(joinpath(_PATH_TO_OPEN_MARKET, "Support.jl"));
