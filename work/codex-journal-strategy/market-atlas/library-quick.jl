# Generate complete, independent market histories after the exact listener replay.
include("library-kernel.jl")

# Use the same settings and checkpoint format as the original sampler.
if abspath(PROGRAM_FILE)==@__FILE__
    @assert occursin("Replay verified 8 full histories",read(joinpath(LIBRARY,"logs","replay.log"),String))
    produce(ARGS,"quick",quick_history)
end
