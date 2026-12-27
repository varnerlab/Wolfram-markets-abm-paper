# Install the locked CPU environment and ensure the simulator comes from this checkout.
import Pkg
Pkg.instantiate(;allow_autoprecomp=false)

# Load each package needed by the market analysis once on this machine.
using CSV, CodecZlib, DataFrames, JLD2, SocialGraphMarkets, Statistics
local_source = joinpath(@__DIR__,"..","..","..","src","SocialGraphMarkets.jl")
@assert realpath(pathof(SocialGraphMarkets))==realpath(local_source)
println("Loaded the market simulator from this repository on Julia ",VERSION,".")
