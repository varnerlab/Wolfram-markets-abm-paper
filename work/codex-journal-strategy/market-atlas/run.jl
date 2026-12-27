# Run the archived simulations from any working directory using the same Julia executable.
using SHA
const ATLAS = @__DIR__
const SCRATCH = normpath(joinpath(ATLAS,"..","tmp"))
const MODES = ("setup","verify","microstate","replay","boltzmann","rebuild")

# Run the original programs separately so their top-level constants cannot affect one another.
function launch(folder,script,args...;workers=1)
    program = joinpath(ATLAS,script)
    command = `$(Base.julia_cmd()) --startup-file=no --project=$ATLAS --threads=$workers,0 --gcthreads=1 $program $args`
    println("Running ",script)
    flush(stdout)
    run(Cmd(command;dir=folder))
end

# Verify every distributed byte before independently recomputing the growth statistics.
function check_release()
    path = joinpath(ATLAS,"Markets-400")
    records = readlines(joinpath(path,"SHA256SUMS"))
    @assert length(records)==417

    # Compare the saved hexadecimal digests with the files as checked out.
    for line in records
        digest,file = split(line,"  ";limit=2)
        actual = bytes2hex(open(sha256,joinpath(path,file)))
        actual==digest || error("Checksum mismatch in $file. Check file integrity and Git line endings.")
    end
    println("Verified 417 checksums.")
    launch(ATLAS,"checks/balanced/verify.jl")
    launch(ATLAS,"checks/balanced/test-read.jl")
end

# Copy only required inputs into a separate working directory. Relative includes stay with the source.
function stage(work,items)

    # Preserve the archive layout for all tables, links and input paths.
    for item in items
        dst = joinpath(work,item)
        mkpath(dirname(dst))
        cp(joinpath(ATLAS,item),dst)
    end
end

# Compare independently generated tables to the published records.
function same_records(work,subdir,files)

    # Read CSVs as bytes to catch rounding or ordering differences, including small changes.
    for file in files
        relative = joinpath(subdir,file)
        read(joinpath(work,relative))==read(joinpath(ATLAS,relative)) || error("Different results in $relative")
    end
    println("Matched ",length(files)," archived tables in ",subdir," byte for byte.")
end

# Reproduce four original histories, both interventions and the exact conditional means.
function microstate(work)
    stage(work,["Markets-400/markets-8192.csv","Markets-400/paths","checks/sampling/targets.jls",
        "checks/microstate/before-final/mixing.csv"])
    launch(work,"checks/microstate/states.jl";workers=4)
    launch(work,"checks/microstate/mixing.jl";workers=4)
    same_records(work,"checks/microstate",["comparisons.csv","mixing.csv"])
end

# Recover the founder assignments, the qualifying sample and the fixed-policy comparisons.
function boltzmann(work)
    stage(work,["qualifying-markets.csv","checks/entropy/measured.csv","checks/entropy/paths",
        "checks/transfer/original512.csv","checks/sampling/targets.jls","Baseline-Markets/attempts.csv",
        "Market-Library/attempts.csv","Baseline-Markets/paths","Market-Library/paths"])
    mkpath(joinpath(work,"checks","boltzmann"))
    launch(work,"checks/boltzmann/founders.jl";workers=4)
    launch(work,"checks/boltzmann/comparisons.jl")
    launch(work,"checks/boltzmann/activity.jl")
    same_records(work,"checks/boltzmann",["all.csv","qualified.csv","selection.csv","settings.csv",
        "cells.csv","matched.csv","by-start.csv","activity.csv","trade-effects.csv"])
end

# Reassemble the sample from the three source collections, including the selection and visual records.
function rebuild(work)
    stage(work,["Markets-400/README.md","checks/balanced/source/qualifying-markets.csv","checks/balanced/attempts.csv",
        "checks/balanced/paths","checks/balanced/prior.csv","checks/balanced/visual-log.csv",
        "checks/balanced/library-page.html","checks/boltzmann/qualified.csv","checks/size/histories.csv",
        "checks/transfer/original512.csv","checks/sampling/targets.jls","Baseline-Markets/rates.csv"])

    # Reuse the original checks and plots for all eligible markets in the two earlier sources.
    for (source,folder) in (("Baseline-Markets","baseline"),("Market-Library","library"))
        stage(work,[joinpath(source,f) for f in ("attempts.csv","reviewed.csv","paths")])
        stage(work,[joinpath("checks",folder,"panels")])
    end
    launch(work,"checks/balanced/assemble.jl")
    launch(work,"checks/balanced/policies.jl";workers=4)
    launch(work,"checks/balanced/library-reader.jl")
    launch(work,"checks/balanced/verify.jl")
    tables = filter(name->endswith(name,".csv"),readdir(joinpath(ATLAS,"Markets-400")))
    same_records(work,"Markets-400",tables)
end

# Use the archived Julia version for the study's versioned settings, random draws and serialized targets.
function main(args)
    VERSION==v"1.13.5" || error("Use Julia 1.13.5 for this archive. With Juliaup, run julia +1.13.5 run.jl setup.")
    Sys.WORD_SIZE==64 || error("Use a 64-bit build of Julia.")
    mode = isempty(args) ? "verify" : first(args)
    mode in MODES || error("Available commands are "*join(MODES,", "))
    (isempty(args) || length(args)==(mode=="replay" ? 2 : 1)) || error("Only replay takes one additional argument, the market seed.")
    ENV["OPENBLAS_NUM_THREADS"] = ENV["VECLIB_MAXIMUM_THREADS"] = "1"
    ENV["JULIA_NUM_PRECOMPILE_TASKS"] = "2"
    ENV["JULIA_IMAGE_THREADS"] = "1"
    ENV["JULIA_LOAD_PATH"] = join(("@","@stdlib"),Sys.iswindows() ? ';' : ':') # exclude globally installed packages

    # Only setup requests package downloads. Verification and all simulation modes can run offline.
    if mode=="setup"
        launch(ATLAS,"setup.jl")
        check_release()
    elseif mode=="verify"
        check_release()
    elseif mode=="replay"
        launch(ATLAS,"checks/microstate/one.jl",args[2])
    else
        mkpath(SCRATCH)

        # Keep generated files separate from the reviewed data and remove only this temporary directory.
        mktempdir(SCRATCH) do work
            task = Dict("microstate"=>microstate,"boltzmann"=>boltzmann,"rebuild"=>rebuild)[mode]
            task(work)
        end
    end
end

# Dispatch one requested operation.
main(ARGS)
