# Copy the figures, their source tables and the two LaTeX tables into the manuscript folder.
# Run run-all.jl first, look at the figures, then run this script and compile paper-arxiv/main.tex.
include(joinpath(@__DIR__, "PaperCommon.jl"))

const PAPER_DIR = joinpath(PAPER_ROOT, "paper-arxiv")
const FIGURES = ("Fig1-Decision", "Fig2-Prices", "Fig3-Forecasts", "Fig4-Volume", "Fig5-Stylized-facts", "FigS1-Robustness")
const TABLES = ("table-forecast-hour", "table-volume-recovery")

"""
    installfigures()

Copy six figures, every source table and two LaTeX tables. Stop if a figure has no caption file.
"""
function installfigures()

    for name in FIGURES
        @assert isfile(joinpath(PAPER_DIR, "figs", name * ".tex")) "write the caption file $name.tex first"
        cp(joinpath(FIGURE_DIR, name * ".pdf"), joinpath(PAPER_DIR, "figs", name * ".pdf"); force=true)
    end

    # Replace the whole data folder, so no table from an earlier figure set stays behind.
    target = joinpath(PAPER_DIR, "figs", "data")
    rm(target; recursive=true, force=true)
    mkpath(target)
    for file in readdir(FIGURE_DATA_DIR)
        cp(joinpath(FIGURE_DATA_DIR, file), joinpath(target, file))
    end

    for name in TABLES
        cp(joinpath(OUTPUT_DIR, "tables", name * ".tex"), joinpath(PAPER_DIR, "sections", name * ".tex"); force=true)
    end
    println("Copied ", length(FIGURES), " figures, ", length(readdir(target)), " source tables and ", length(TABLES), " LaTeX tables.")
    return nothing
end

installfigures()
