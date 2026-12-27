# Restrict both fast paths to the five-state policy used in the scaling runs.
function check_inputs(pilot)

    # The two venues share a policy format and have separate random streams.
    for m in pilot.markets
        @assert m.number_of_colors == m.number_of_bins == 5 && m.maxstep == 1
        @assert m.reading isa Engine.SocialGraphMarkets.ReadColors
        @assert m.rounding isa Engine.SocialGraphMarkets.RoundHalfAwayFromZero
        @assert iszero(m.news) && !any(m.pricesensitive)
        @assert m.powers == [1,3,9,27,81,243]
        @assert all(x -> 0 <= x < 243, m.rules)
    end
end

# Each policy has five bins and one base-three digit per bin.
@inline function decide(s,waiting,reset,move,seen,degree,rules,i,powers)

    # A waiting trader holds the end state. A completed order triggers the post-trade reset.
    if !iszero(waiting)
        return s
    elseif abs(s) == 2
        return sign(s)*reset
    end

    # With five colors and five bins the signal is the rounded average over all links.
    d = max(degree,one(degree)) # an isolated investor sees zero
    b = sign(seen) * div(abs(seen) + div(d,oftype(d,2)),d) # round half away from neutral
    @inbounds divisor = powers[b + oftype(b,3)] # bin -2 begins at index 1
    @inbounds rule = rules[i,s + oftype(s,2)] # state -1 begins at column 1
    delta = rem(div(rule,divisor),oftype(s,3)) - one(s) # map digits 0, 1, 2 to -1, 0, 1
    return s + ifelse(iszero(move),delta,move)
end

# The CPU draws attention and independent news in the same sequence as the original.
function cpu_update!(pilot,orders,moves)

    # Update each exchange using the last published neighbor colors.
    for (h,m) in pairs(pilot.markets)
        g = m.graph
        reset = pilot.resets[h]
        out = orders[h]
        move = moves[h]

        # Each neighbor contributes its last color or zero.
        @inbounds for i in eachindex(m.colors)
            links = g.followed[i]
            weights = g.attention[i]
            seen = 0

            # Keep the original draw for every edge, even for a waiting trader.
            for k in eachindex(links)
                seen += ifelse(rand(m.attentionrng) < weights[k],m.lastcolors[links[k]],0)
            end

            # Keep the independent draw even though its probability is zero in this setup.
            rand(m.newsrng)
            x = decide(m.colors[i],m.waiting[i],reset[i],Int(move[i]),seen,length(links),m.rules,i,m.powers)
            m.colors[i] = x
            out[i] = ifelse(abs(x)==2,sign(x),0) # only end states submit an order
        end
    end
end

# Supply the selected decision routine to the copied router.
function with_update(update!)
    return (state,t,event;kwargs...) -> Engine.paired_step!(update!,state,t,event;kwargs...)
end
