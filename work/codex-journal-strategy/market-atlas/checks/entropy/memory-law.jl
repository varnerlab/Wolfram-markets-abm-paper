# Solve a single exposed investor with independent refresh probability r on each repeat.
include("ensemble.jl")
using LinearAlgebra

# For an external sequence of queries, each instruction retains the original Boltzmann marginal.
function memory_law(p,r)
    K = (1-r)*I(3)+r*ones(3)*p'
    @assert K'*p≈p && Diagonal(p)*K≈K'*Diagonal(p)
    delta = [-1,0,1].-(p[3]-p[1]) # center the step under the original distribution
    variance = sum(p.*delta.^2)

    # Verify the autocorrelation on the visit clock, including the fixed and independent limits.
    for k in (1,2,10,50)
        corr = sum(p.*delta.*(K^k*delta))/variance
        @assert abs(corr-(1-r)^k)<1e-12
    end
    rate = -sum(p[i]*K[i,j]*log(K[i,j]) for i in 1:3 for j in 1:3 if K[i,j]>0)
    return K,rate
end

# Keep the current three instructions in the transient state so the choice of which one to read can be endogenous.
function escape(j,h,b,r)
    @assert b!=0 && 0<=r<=1
    p = cell(j,h,b).p
    K,rate = memory_law(p,r)
    codes = collect(Iterators.product(-1:1,-1:1,-1:1))[:]
    states = [(s,c) for s in -1:1 for c in codes]
    index = Dict(state=>i for (i,state) in enumerate(states))
    m = length(index)
    @assert m==81
    Q = zeros(m,m)
    buy = zeros(m)
    sell = zeros(m)
    start = zeros(m)

    # Independently refreshing an unseen cell leaves its initial law unchanged.
    for (i,(s,c)) in enumerate(states)
        row = s+2 # interior states start at −1
        start[i] = s==0 ? prod(p[u+2] for u in c) : 0.0

        # Each nonterminal move updates both the chosen instruction and the investor's private state.
        for a in -1:1
            w = K[c[row]+2,a+2]
            target = s+a

            # Stop as soon as the investor reaches a buy or sell intention.
            if target==2
                buy[i] += w
            elseif target== -2
                sell[i] += w
            else
                nc = Base.setindex(c,a,row)
                Q[i,index[(target,nc)]] += w
            end
        end
    end
    @assert sum(start)≈1 && vec(sum(Q;dims=2))+buy+sell≈ones(m)
    by60 = 1-sum((Q')^60*start)
    hit = p[1]^2+p[3]^2
    reach = hit
    share = p[3]^2/hit
    wait = Inf

    # Any positive refresh probability permits escape from all cycles. Use the absorbing chain equations.
    if r>0
        answers = (I-Q)\hcat(buy,sell,ones(m))
        u,d,wait = vec(start'*answers)
        reach = u+d
        @assert isapprox(reach,1;atol=1e-10)
        share = u/reach
    else
        @assert abs(by60-hit)<1e-12 && sum(start.*(Q*buy))≈p[3]^2
    end

    # The fully refreshed solution must agree with the three-state random walk.
    if r==1
        @assert share≈p[3]^2/hit && wait≈2(p[1]+p[3])/hit
    end
    return (;j,h,b,r,step_entropy=-sum(p.*log.(p)),rate,lag10=(1-r)^10,by60,reach,share,wait)
end

# Use one fixed, moderate signal for the exact example and check its sign-reversed counterpart.
rows = [escape(j,0.0,1,r) for j in (-0.75,0.75) for r in (0.0,0.001,0.01,0.05,0.1,0.25,0.5,1.0)]
out = DataFrame(rows)
a,b = out[1:8,:],out[9:16,:]
@assert a.by60≈b.by60 && a.share+b.share≈ones(8) && a.rate≈b.rate
CSV.write(joinpath(OUT,"memory-law.csv"),out)
println("Checked 16 transient chains and all geometric visit correlations.")
