# Solve the isolated response of a new investor to a constant nonzero or zero input.
include("ensemble.jl")

# Enumerate each three-step column and follow the deterministic state until an endpoint or a cycle.
function isolated(j,h,b)
    p = cell(j,h,b).p
    mass = zeros(3)
    paths = 0

    # Column entries apply at private states −1, 0 and +1. All paths begin at zero.
    for down in -1:1, middle in -1:1, up in -1:1
        col = (down,middle,up)
        probability = prod(p[a+2] for a in col)
        s = 0
        visited = Set{Int}()

        # An interior state visited twice under the same input leads to an infinite cycle.
        while abs(s)<2 && !(s in visited)
            push!(visited,s)
            s += col[s+2]
        end
        paths += 1
        k = abs(s)==2 ? 2+sign(s) : 2 # indices for sell, no endpoint and buy
        mass[k] += probability
    end
    @assert paths==27 && sum(mass)≈1
    @assert mass[1]≈p[1]^2 && mass[3]≈p[3]^2
    @assert mass[3]/mass[1]≈exp(4(h+j*b/2))
    hit = mass[1]+mass[3]

    # For nonzero input, independent repeat draws produce a random walk with transient states −1, 0, +1.
    walked = missing
    duration = missing

    # Zero signals stay fixed in both experiments.
    if b!=0
        q,r,u = p
        matrix = [1-r (-u) 0.0; (-q) 1-r (-u); 0.0 (-q) 1-r]
        walked = (matrix \ [0.0,0.0,u])[2] # start at the middle state
        duration = (matrix \ ones(3))[2]
        @assert walked≈mass[3]/hit && duration≈2(q+u)/hit
    end
    return (;j,h,b,walked,duration,down=p[1],hold=p[2],up=p[3],sell=mass[1],cycle=mass[2],buy=mass[3],hit,buy_share=mass[3]/hit)
end

# Test the result for the founder distribution and all four birth fields at every signal.
rows = [isolated(j,h,b) for j in (-0.75,0.0,0.75) for h in (-0.375,-0.005,0.0,0.005,0.375) for b in -2:2]
CSV.write(joinpath(OUT,"fixed-signal.csv"),DataFrame(rows))
println("Verified ",length(rows)*27," weighted paths with a constant input and 60 transient systems.")
println(isolated(0.75,0.0,1))
println(isolated(0.75,0.0,2))
