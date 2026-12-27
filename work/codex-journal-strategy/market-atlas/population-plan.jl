# Keep the paired comparison and the additional search for examples identifiable.
include("sample-metrics.jl")
const BANK = "checks/populations"
const SIDES = [8,12,16,24,32] # two venues with side squared seats each
const CHOICES = [31,15,39,7]
const REFERENCE = deserialize(TARGET_FILE)[1]
const EXTRA = [c.config for c in PRIOR_GRID if c.reset=="reverse" && c.width==0.375]
mkpath(BANK)

# Scale total shares and dealer cash by the number of seats on that venue.
function scenario(group,side,id,seed)
    c = PRIOR_GRID[id]
    population = 2side^2

    # The paired control varies only dealer inventory and its corresponding cash.
    root = group=="root" || (group=="search" && side in (14,18))
    inventory = root ? 125side : 2000*side^2÷256 # square root or proportional to seats
    @assert root ? inventory*16==2000side : inventory*256==2000side^2
    saved = group=="matched" && side==16
    prefix = group=="root" ? "root" : "history"
    file = saved ? record_file(id,seed) : joinpath(BANK,"$prefix-$population-$id-$seed.csv.gz")
    return (;group,side,population,inventory,c...,seed,file)
end

# Reuse the 48 previously selected 512-seat records, including every failure.
function jobs(group,side)
    @assert group=="search" ? side in (14,16,18) : side in SIDES

    # Apply the same twelve news and dealer streams to all five sizes.
    if group in ("matched","root")
        @assert group!="root" || side!=16
        return [scenario(group,side,k,s) for s in CONFIRM for k in CHOICES]

    # Broaden the policy distribution using separate starts for the two additional populations.
    elseif group=="search"
        seeds = side==16 ? (58900002:4:58900030) : (59000002:4:59000014)
        return [scenario(group,side,k,s) for s in seeds for k in EXTRA]
    end
    error("Unknown comparison")
end

# Verify input identity and read the entire series before scoring it.
function read_path(c)
    t = CSV.read(c.file,DataFrame;ntasks=1)
    @assert t.minute==1:2340 && all(isfinite,t.price) && all(>(0),t.price)
    @assert all(t.purchases.>=0) && all(t.sales.>=0)
    @assert all(k->all(==(c[k]),t[!,k]),(:config,:graph,:social,:reset,:width,:seed))

    # The original 512-seat archive predates explicit size columns.
    if c.group!="matched" || c.side!=16
        @assert all(k->all(==(c[k]),t[!,k]),(:side,:population,:inventory,:group))
    end
    return t
end
