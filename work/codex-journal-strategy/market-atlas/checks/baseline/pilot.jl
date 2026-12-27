# Measure the two interventions on the first 64 starts, regardless of baseline qualification.
include("pilot-engine.jl")

# Check the four balanced groups and freeze all 256 assignments before running the alternatives.
function pilot_plan()
    all_cases = CSV.read(joinpath(LIBRARY,"design.csv"),DataFrame;ntasks=1,stringtype=String)
    chosen = sort(filter(r->r.population==131072 && r.case_index<=64,all_cases),:case_index)
    @assert chosen.case_index==1:64 && allunique(chosen.seed)
    @assert all(g->nrow(g)==16,groupby(chosen,:graph))
    jobs = DataFrame([merge(pilot_case(NamedTuple(r),arm),(;arm=first(arm))) for r in eachrow(chosen) for arm in CONDITIONS])
    file = joinpath(PILOT_DIR,"design.csv")
    @assert nrow(jobs)==256 && allunique(jobs,[:seed,:arm]) && allunique(jobs,[:seed,:config])

    # A resumed job must reproduce its original assignment exactly.
    if isfile(file)
        @assert isequal(jobs,CSV.read(file,DataFrame;ntasks=1,stringtype=String))
    else
        save_table(file,jobs)
    end
    return jobs
end

# Wait for the parent batch to finish and compare each actual baseline with its recorded assignment.
function pilot_block(jobs,b)
    start = time()
    block = filter(r->cld(r.case_index,16)==b,jobs)
    firstcase = NamedTuple(first(eachrow(block)))
    saved = joinpath(LIBRARY,"runs",firstcase.group,"attempts.csv")

    # Never count a baseline twice or substitute a different start.
    while !isfile(saved)
        @assert time()-start<7200 "Baseline batch did not arrive within two hours"
        sleep(10)
    end
    baseline = CSV.read(saved,DataFrame;ntasks=1,stringtype=String)
    keys = names(block,Not(:arm))
    @assert isequal(baseline[:,keys],block[block.arm.=="base",keys])

    # Test the large-market implementation using the first preassigned baseline.
    if b==1
        replayed = pilot_history(firstcase)
        @assert isequal(replayed,CSV.read(first(baseline.output),DataFrame;ntasks=1))
        println("Reproduced the first 131072-investor baseline in all 26 columns.")
        flush(stdout)
    end
    output = Vector{NamedTuple}(undef,nrow(block))

    # Recompute baseline scores from disk and run each of the three changes from the same start.
    Threads.@threads :greedy for j in 1:nrow(block)
        c = NamedTuple(block[j,:])
        row = generate_one(c,pilot_history)
        @assert c.arm!="base" || row.cached
        output[j] = row
    end
    result = DataFrame(output)
    @assert allunique(result.output) && count(==("base"),result.arm)==16

    # Confirm identical minute counts of strong public news and check all seven decisions.
    for g in groupby(result,:seed)
        @assert nrow(g)==4 && only(unique(g.population))==131072 && length(unique(g.graph))==1
        paths = [CSV.read(f,DataFrame;ntasks=1,select=[:strong,:price]) for f in g.output]
        @assert all(x->x.strong==first(paths).strong,paths)
        @assert allunique([x.price for x in paths])
        @assert all(r->r.accepted==iszero(r.failures),eachrow(g))
    end
    save_table(joinpath(PILOT_DIR,"block-$b.csv"),result)
    println("Verified ",16b," matched starts out of 64.")
    flush(stdout)
    return result
end

# Keep the pilot ledger separate from the 2,048 baseline attempts.
function run_pilot()
    tests = CSV.read(joinpath(PILOT_DIR,"software.csv"),DataFrame;ntasks=1)
    @assert nrow(tests)==4 && all(tests.verified)
    jobs = pilot_plan()
    result = vcat([pilot_block(jobs,b) for b in 1:4]...)
    @assert isequal(jobs,result[:,names(jobs)])
    save_table(joinpath(PILOT_DIR,"histories.csv"),result)
end

# Run the complete 64-start comparison as a resumable job.
if abspath(PROGRAM_FILE)==@__FILE__
    run_pilot()
end
