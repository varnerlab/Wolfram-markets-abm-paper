# Shared paths, names, readers and resampling for the paper's analysis, figures and tables.
# Every script in this folder includes this file. Run the scripts from the repository root with
# julia --startup-file=no --project=studies studies/figures/paper/<script>.jl
using CSV
using DataFrames
using Statistics
using LinearAlgebra
using Random
using Printf
using SHA
using JSON
using CodecZlib

# Inputs come from the policy-timing study. Outputs go to a separate folder, so the saved study
# results stay untouched.
const PAPER_ROOT = normpath(joinpath(@__DIR__, "..", "..", ".."))
const RESULTS_DIR = joinpath(PAPER_ROOT, "studies", "figures", "results")
const STUDY_DIR = joinpath(RESULTS_DIR, "policy-timing", "julia-1.13.5")
const OUTPUT_DIR = joinpath(RESULTS_DIR, "paper-julia")
const ANALYSIS_DIR = joinpath(OUTPUT_DIR, "analysis")
const FIGURE_DIR = joinpath(OUTPUT_DIR, "figs")
const FIGURE_DATA_DIR = joinpath(FIGURE_DIR, "data")

# The study froze its protocol and design text before any outcome was analyzed.
const PROTOCOL_SHA256 = "7b9849fb375d80f442a46d0265629ab15eb16917b9f923c2c6c9377d11cac031"
const DESIGN_SHA256 = "058ef1022d52939583410f91655f1dad4b44bd08da0610d1347464a2e01f07fd"

# Codes used in the saved minute records. The study lists the policies in this order.
const POLICIES = ("reference", "neutral", "reverse")
const OBSERVERS = ("fixed", "sampled")
const ARMS = ("background", "background_earnings")
const GRAPHS = ("grid", "random", "smallworld", "preferential")
const BOOTSTRAP_DRAWS = 20_000

# Figures list the policies from the fastest recovery to the slowest.
const PLOT_POLICIES = ("neutral", "reference", "reverse")
const POLICY_NAMES = Dict("neutral" => "Return to neutral", "reference" => "Stay or reverse",
                          "reverse" => "Reverse")

"""
    readtable(path) -> DataFrame

Read a CSV file, decompressing it first when the name ends in `.gz`.
"""
function readtable(path::AbstractString)

    # CSV.jl parses each decimal number to the nearest Float64, so saved values round-trip exactly.
    if endswith(path, ".gz")
        bytes = transcode(GzipDecompressor, read(path))
        return CSV.read(bytes, DataFrame)
    end
    return CSV.read(path, DataFrame)
end

"""
    writetable(path, frame)

Write a DataFrame as CSV, compressing it when the name ends in `.gz`, and create the folder if needed.
"""
function writetable(path::AbstractString, frame::DataFrame)

    mkpath(dirname(path))
    if endswith(path, ".gz")
        buffer = IOBuffer()
        CSV.write(buffer, frame)
        write(path, transcode(GzipCompressor, take!(buffer)))
    else
        CSV.write(path, frame)
    end
    return path
end

"""
    readprotocol() -> Dict

Read the study protocol and fail if its bytes differ from the frozen version.
"""
function readprotocol()

    raw = read(joinpath(STUDY_DIR, "protocol.json"))
    @assert bytes2hex(sha256(raw)) == PROTOCOL_SHA256 "protocol.json differs from the frozen protocol"
    design = read(joinpath(STUDY_DIR, "design.txt"))
    @assert bytes2hex(sha256(design)) == DESIGN_SHA256 "design.txt differs from the frozen design"
    protocol = JSON.parse(String(raw))
    @assert protocol["design"] == String(design)
    return protocol
end

"""
    studymarkets(protocol) -> DataFrame

Return the 200 experiment markets in protocol order, with columns `seed` and `graph`.
"""
function studymarkets(protocol)

    seeds = Int[]
    graphs = String[]
    for entry in protocol["protocol"]["seeds"]
        push!(seeds, Int(entry[1]))
        push!(graphs, String(entry[2]))
    end

    # The design uses 50 markets of each network type.
    @assert allunique(seeds) && length(seeds) == 200
    for graph in GRAPHS
        @assert count(==(graph), graphs) == 50
    end
    return DataFrame(seed=seeds, graph=graphs)
end

"""
    seedweights(groups, seed; draws=BOOTSTRAP_DRAWS) -> Matrix{Float64}

Return a draws × markets matrix of resampling counts. Each draw resamples whole markets with
replacement within each group, so a draw keeps the number of markets in every group.
"""
function seedweights(groups::AbstractVector, seed::Integer; draws::Integer=BOOTSTRAP_DRAWS)

    # List the market positions in each group, in order of first appearance.
    labels = unique(groups)
    members = Vector{Vector{Int}}()
    for label in labels
        push!(members, findall(==(label), groups))
    end

    # Count how often each market is drawn. Every draw resamples every group.
    rng = Xoshiro(seed)
    weights = zeros(draws, length(groups))
    for d in 1:draws
        for index in members
            for _ in 1:length(index)
                pick = index[rand(rng, 1:length(index))]
                weights[d, pick] += 1
            end
        end
    end
    @assert all(sum(weights; dims=2) .== length(groups))
    return weights
end

"""
    nanmean(x)

Mean of the finite entries of `x`, or `NaN` when there are none.
"""
function nanmean(x::AbstractVector)
    kept = filter(isfinite, x)
    return isempty(kept) ? NaN : mean(kept)
end

"""
    nanmedian(x)

Median of the finite entries of `x`, or `NaN` when there are none.
"""
function nanmedian(x::AbstractVector)
    kept = filter(isfinite, x)
    return isempty(kept) ? NaN : median(kept)
end

"""
    policyname(code)

Return the name the paper uses for a policy code, such as "Stay or reverse" for `reference`.
"""
policyname(code::AbstractString) = POLICY_NAMES[String(code)]
