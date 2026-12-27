# Exercise both halves of the offline export on the reviewed archives.
include("library-reader.jl")
include("verify.jl")

# Use the same benchmark as the original screening program.
using Serialization
include("library-export.jl")
b = DataFrame(p10=REFERENCE.bounds[:,1],p90=REFERENCE.bounds[:,3])
l = DataFrame(maximum_rmse=REFERENCE.tolerance)
c = REFERENCE.curves
t = read_outcomes(joinpath(LIBRARY,"prior-checked.csv"))

# Recheck every previous price and both SVG views at their final paths.
for (i,row) in enumerate(eachrow(t))
    r = merge(NamedTuple(row),(;path=joinpath("paths",basename(row.path)),number=i))
    x = visual_item(r)
    p = verify_record(r,b,c,l)
    @assert count("data:image/svg+xml;base64,",x)==2

    # Validate every pair of coordinates on both views.
    for (k,prefix) in enumerate(("market","sessions"))
        svg = read(joinpath(PANELS,"$prefix-$(r.seed).svg"),String)
        check_panel(svg,k==2,p)
    end
end
println("Verified the index, minute data and original chart coordinates for ",nrow(t)," histories.")
