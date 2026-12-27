# Prepare private sheets by seed and price digest while new batches are still running.
include("library-export.jl")

# Record the exact snapshot separately from the final, independently rebuilt catalog.
function review_stage(stage)
    @assert stage in ("first","remaining")
    firstfile = joinpath(LIBRARY,"first.csv")
    if stage=="first"

        # Use only the completed attempts from one atomically written ledger.
        t = CSV.read(joinpath(LIBRARY,"completed.csv"),DataFrame;ntasks=1,types=Dict(:mask=>String))
        @assert !isfile(firstfile) && nrow(t)<2048
        accepted = filter(:accepted=>identity,t)
        accepted.output = [joinpath(library_folder(r),"$(r.seed).csv.gz") for r in eachrow(accepted)]
        digests = String[]

        # Recompute each of the seven decisions before displaying any price to the reviewer.
        for r in eachrow(accepted)
            price = CSV.read(r.output,DataFrame;ntasks=1,select=[:price]).price
            s = score(observations(price,1),REFERENCE)
            @assert s.accepted && r.mask=="1111111" && all(k->isapprox(s[k],r[k]),TEST_NAMES)
            push!(digests,bytes2hex(sha256(reinterpret(UInt8,price))))
        end
        accepted.price_digest = digests
        sort!(accepted,[:population,:case_index];rev=[true,false])
    else

        # Reconcile prior review with the final export by both seed and complete price history.
        @assert isfile(joinpath(LIBRARY,"verified.txt"))
        t = CSV.read(joinpath(COLLECTION,"markets.csv"),DataFrame;ntasks=1)
        seen = CSV.read(firstfile,DataFrame;ntasks=1)
        accepted = antijoin(t,seen;on=[:seed,:price_digest])
        @assert nrow(accepted)+nrow(seen)==nrow(t)
        accepted.output = [joinpath(library_folder(r),"$(r.seed).csv.gz") for r in eachrow(accepted)]
    end
    @assert allunique(accepted.seed) && allunique(accepted.price_digest)
    review_pages(accepted)
    save_table(joinpath(LIBRARY,"$stage.csv"),select(accepted,:seed,:price_digest))
    println("Inspect ",nrow(accepted)," records on ",cld(nrow(accepted),5)," sheets.")
end

# Select the current review stage explicitly.
if abspath(PROGRAM_FILE)==@__FILE__
    review_stage(only(ARGS))
end
