# Compute the policy law directly from the three possible steps at one signal.
using Statistics, CSV, DataFrames, Printf
const OUT = "checks/entropy"

# A normalization for one policy cell. The scalar fields are common to all three interior states.
function cell(j,h,b;mu=0.0,beta=1.0)
    x = b/2 # signals span −2 through +2
    y = beta*(h+j*x)
    z = 1+2exp(-beta*mu)*cosh(y)
    p = [exp(y*a-beta*mu*abs(a))/z for a in -1:1]
    step = p[3]-p[1]
    activity = p[1]+p[3]
    entropy = -sum(p.*log.(p))
    return (;step,activity,entropy,p,logz=log(z),variance=activity-step^2)
end

# Multiply the independent single-cell partition functions, accumulating their logarithms.
function ensemble(j,h=0.0;mu=0.0,beta=1.0)
    zs = [cell(j,h,b;mu,beta) for b in -2:2]
    x = collect(-2:2)./2
    logZ = 3sum(c->c.logz,zs) # each neighborhood signal occurs in three rows
    S = 3sum(c->c.entropy,zs)
    D = 3sum(c->c.step,zs)
    A = 3sum(x.*getproperty.(zs,:step))
    L = 3sum(c->c.activity,zs)
    variance = 3sum(x.^2 .*getproperty.(zs,:variance))
    E = -h*D-j*A+mu*L
    @assert isapprox(S,logZ+beta*E;atol=5e-13)
    return (;j,h,mu,beta,logZ,S,effective=exp(S),D,A,L,variance,E)
end

# Count how many distinct policies yield each sum of b times the step, which is twice alignment.
function density()
    states = Dict(0=>1)

    # Convolution adds the three possible increments from one cell at a time.
    for _ in 1:3, b in -2:2
        next = Dict{Int,Int}()

        # Sum the degeneracies of all precursor policies yielding a given updated alignment.
        for (k,multiplicity) in states, a in -1:1
            u = k+b*a
            next[u] = get(next,u,0)+multiplicity
        end
        states = next
    end
    counts = [states[k] for k in -18:18]
    @assert sum(counts)==3^15 && counts==reverse(counts) && first(counts)==3^3
    return DataFrame(A=collect(-18:18)./2,count=counts,log_count=log.(counts))
end

# Check the scalar model against every cell of the actual founder and news-conditioned distributions.
function check_engine()
    comparisons = NamedTuple[]

    # The two mirror distributions must agree for every fixed signed news score, including strong news.
    for j in (-0.75,0.0,0.75)
        inputs = Engine.construct_inputs((;social=j,width=0.375))
        mirror = Engine.construct_inputs((;social=-j,width=0.375))
        @assert inputs.settings.hold==inputs.settings.lean==0 && inputs.settings.maxstep==1
        @assert inputs.settings.bins==inputs.settings.colors==5
        @assert sort([0.0;Engine.NEWS_BETA.*collect(keys(inputs.mixes))])==collect(FIELDS)

        # Include zero for the initial draw only.
        for h in FIELDS
            q = h/Engine.NEWS_BETA
            p = iszero(h) ? Engine.buildentrymix(inputs.settings).chances : inputs.mixes[q].chances
            alt = iszero(h) ? Engine.buildentrymix(mirror.settings).chances : mirror.mixes[q].chances
            exact = [cell(j,h,b).p[a] for _ in 1:3, b in -2:2, a in 1:3]
            @assert maximum(abs,p.-exact)<5e-15 && p==reverse(alt;dims=2)
            metrics = ensemble(j,h)
            @assert abs(metrics.S+sum(p.*log.(p)))<1e-12
            push!(comparisons,(;metrics...,max_error=maximum(abs,p.-exact)))
        end
    end
    CSV.write(joinpath(OUT,"entry.csv"),DataFrame(comparisons))
    println("Verified ",length(comparisons)*45," cell probabilities, including all signed news scores.")
end

# Cross-check all zero-field predictions by independent counting and numerical derivatives.
function write_theory()
    table = density()
    @assert isapprox(ensemble(0.0).variance,5.0)
    grid = DataFrame([ensemble(j) for j in -3.0:0.01:3.0])

    # Sum over alignment classes with their exact multiplicities.
    for row in eachrow(grid)
        j = row.j
        w = table.count.*exp.(j.*table.A)
        p = w./sum(w)
        @assert abs(log(sum(w))-row.logZ)<1e-12 && abs(sum(p.*table.A)-row.A)<1e-12
        @assert abs(sum(p.*(table.A.-row.A).^2)-row.variance)<1e-12
        @assert abs(row.S-ensemble(-j).S)<1e-12 && abs(row.A+ensemble(-j).A)<1e-12
        delta = 1e-5
        hi,lo = ensemble(j+delta),ensemble(j-delta)
        @assert abs((hi.S-lo.S)/(2delta)+j*row.variance)<1e-8
        @assert abs((hi.A-lo.A)/(2delta)-row.variance)<1e-8
    end
    CSV.write(joinpath(OUT,"multiplicity.csv"),table)
    CSV.write(joinpath(OUT,"theory.csv"),grid)
    println("Counted ",sum(table.count)," policies in ",nrow(table)," classes, ",table.count[19]," at A=0.")
    println("Contrarian ",ensemble(-0.75))
    println("Following  ",ensemble(0.75))
end

# Use the same engine version and input definitions as the pilot.
if abspath(PROGRAM_FILE)==@__FILE__
    include("library-generate.jl")
    check_engine()
    write_theory()
end
