# Check the saved records of the four replay markets and report the continuity test.
# The replay markets ran straight through the times at which the experiment copies its markets.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "MarketRecords.jl"))

"""
    checkreplay()

Read one replay market per network type and print the saved result of the continuity test.
"""
function checkreplay()

    markets = studymarkets(readprotocol())
    for i in 1:4
        readmarket(48000 + i, markets.graph[i]; group="replay")
    end
    println("Checked the records of 4 replay markets.")
    println(strip(read(joinpath(STUDY_DIR, "replay-verified.txt"), String)))
    return nothing
end

checkreplay()
