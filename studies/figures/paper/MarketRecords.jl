# Reading and checking the minute records of one matched pair of markets.

"""
    readmarket(seed, graph; group="experiment") -> DataFrame

Read one market from a folder of the study, `experiment` or `replay`, and check its coverage,
accounting and shared starting conditions.
"""
function readmarket(seed::Integer, graph::AbstractString; group::AbstractString="experiment")

    frame = readtable(joinpath(STUDY_DIR, group, "wait-1", "$graph-$seed.csv.gz"))
    @assert all(frame.seed .== seed) && all(frame.graph .== graph)
    @assert length(unique(frame.prior_close)) == 1 && all(frame.prior_close .> 0)
    @assert all(frame.price .> 0) && all(isfinite, frame.price) && nrow(frame) == 2160

    # Sales minus purchases equal the change in the two dealers' holdings.
    @assert frame.sales .- frame.purchases == frame.end_a .+ frame.end_b .- frame.start_a .- frame.start_b
    @assert all(Matrix(frame[:, [:end_a, :end_b, :start_a, :start_b]]) .>= 1)
    @assert all(frame.repeats .<= frame.placed)
    @assert all(frame.repeated_fills .<= frame.purchases .+ frame.sales)
    @assert all(frame.inherited .<= frame.purchases .+ frame.sales)
    carried = frame.inherited_repeated_fills
    @assert all(0 .<= carried .<= frame.inherited) && all(carried .<= frame.repeated_fills)
    @assert all(frame.repeated_fills .- carried .<= frame.purchases .+ frame.sales .- frame.inherited)

    # Five-second patience limits inherited fills to the first minute of each phase.
    later = .!in.(frame.minute, Ref((1, 61)))
    @assert all(frame.inherited[later] .== 0)
    @assert all(frame.repeated_fills[later .& (frame.policy .== "neutral")] .== 0)

    # The first grid market has delayed fills of six rapid orders from the report.
    if seed == 61001
        row = frame[(frame.arm .== "background_earnings") .& (frame.policy .== "neutral") .&
                    (frame.observers .== "fixed") .& (frame.minute .== 61), :]
        @assert (row.inherited[1], row.inherited_repeated_fills[1], row.repeated_fills[1]) == (8, 6, 37)
    end

    # Each branch starts from the dealer holdings of the shared stay-or-reverse market.
    for arm in ARMS
        reference = frame[(frame.arm .== arm) .& (frame.phase .== "report") .& (frame.policy .== "reference") .&
                          (frame.observers .== "fixed"), :]
        for (phase, minutes) in (("report", 1:60), ("recovery", 61:180))
            for policy in POLICIES
                for observers in OBSERVERS
                    branch = frame[(frame.arm .== arm) .& (frame.phase .== phase) .& (frame.policy .== policy) .&
                                   (frame.observers .== observers), :]
                    @assert branch.minute == minutes
                    for venue in ("a", "b")
                        starts = branch[!, "start_" * venue]
                        ends = branch[!, "end_" * venue]
                        @assert starts[2:end] == ends[1:end-1]
                        if phase == "report"
                            @assert starts[1] == reference[1, "start_"*venue]
                        else
                            @assert starts[1] == reference[end, "end_"*venue]
                        end
                    end
                end
            end
        end
    end
    return frame
end
