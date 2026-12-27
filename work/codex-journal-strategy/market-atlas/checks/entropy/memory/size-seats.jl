# Use the original market, price formation, entry and scoring objects at every size.
include("../../../warm-attention.jl")
const SGM = Engine.SocialGraphMarkets
const TRIALS = "checks/size"
const CHUNK = 128 # seats sharing a conservative lower bound on cash
const DIGITS = [rem(div(code,3^j),3)-1 for code in 0:242, j in 0:4] # five ternary policy entries

# Re-encode the five moves in reverse order, keeping each seat's zero-signal move.
const MIRROR = [sum((DIGITS[i,6-j]+1)*3^(j-1) for j in 1:5) for i in 1:243]
@assert DIGITS[MIRROR.+1,:]==reverse(DIGITS;dims=2)
@assert MIRROR[MIRROR.+1]==0:242

# Track a private cell's first use separately from repeated decisions by the same investor.
const FIELDS = (-0.375,-0.005,0.0,0.005,0.375)
decision_counts() = zeros(Int,5,5,3,2,2) # birth field, input, move, visit class, period

# Track listeners, other active seats and births separately for each venue.
function work_area(m,limit,rng,reflect,counts,redraw,j,innovation)
    n = length(m.cash)
    @assert iseven(limit) && 0<=limit<=2n && m.steps==0
    access = randperm(rng,n).<=limit÷2
    people = findall(access)
    @assert length(people)==limit÷2
    links = Int[]
    weights = Float64[]
    offset = [1]

    # Lay out the listener edges contiguously, preserving all original link probabilities.
    for i in people
        append!(links,m.graph.followed[i])
        append!(weights,m.graph.attention[i])
        push!(offset,length(links)+1)
    end

    # Save cumulative probabilities from the installed policy factory for every possible birth field.
    cdf = zeros(5,5,2)
    inputs = Engine.construct_inputs((;social=j,width=0.375))

    # All three states use the same probabilities at a given signal level.
    for (index,h) in enumerate(FIELDS)
        mix = h==0 ? Engine.buildentrymix(inputs.settings) : inputs.mixes[h/Engine.NEWS_BETA]
        @assert mix.chances[1,:,:]==mix.chances[2,:,:]==mix.chances[3,:,:]
        cdf[index,:,1] = mix.chances[1,:,1]
        cdf[index,:,2] = mix.chances[1,:,1]+mix.chances[1,:,2]
    end
    return (;reflect,counts,redraw,innovation,cdf,used=zeros(UInt16,n),fields=zeros(Int,n),people,access,links,weights,offset,live=findall(.!access),sleeping=fill(false,n),
        low=fill(m.startcash,cld(n,CHUNK)),births=collect(1:n),selected=Int[],ready=Int[])
end

# A headline or a replacement breaks an otherwise deterministic cycle.
@inline function wake!(v,i)

    # Listeners always update explicitly. Other seats enter the list just once.
    if v.sleeping[i]
        v.sleeping[i] = false
        push!(v.live,i)
    end
end

# Generate independent Bernoulli opportunities from the distances between consecutive successes.
function headlines!(r,m,v,t,p,event,h)
    score = r.scores[t]
    chance = p*abs(score)
    @assert 0<chance<1
    direction = Int8(sign(score))
    n = length(m.cash)

    # Record the field at birth, which is set by the prior second's entry distribution.
    if !isnothing(v.counts) && !isempty(v.births)
        birth_field = t==1 ? 0.0 : Engine.NEWS_BETA*r.scores[t-1] # founders have no news bias
        field = only(findall(==(birth_field),FIELDS))

        # Clear the former occupant's use record before any policy query.
        @inbounds for i in v.births
            @assert m.born[i]==t-1
            v.used[i] = 0
            v.fields[i] = field
        end
    end

    # Transform every founder and each new entrant exactly once, before their first update.
    if v.reflect

        # Each column of m.rules is one private state with five encoded signal responses.
        @inbounds for i in v.births, col in 1:3
            m.rules[i,col] = MIRROR[m.rules[i,col]+1] # policy codes begin at zero
        end
    end

    # Each replacement draws its own interpretation in seat order, just as at initialization.
    @inbounds for i in v.births
        r.contrarians[i] = rand(r.entry_rng)<r.entrant_chance[t]
    end

    # Clear the previous sparse moves before scheduling this update.
    @inbounds for i in v.selected
        r.moves[i] = 0
    end
    empty!(v.selected)
    multiplier = -1/log1p(-chance) # an exponential waiting time rounded up is geometric
    i = 0

    # An occupied endpoint or a waiting order cannot react to the headline.
    while true
        i += 1+floor(Int,randexp(r.attention_rng)*multiplier)
        i>n && break
        (m.waiting[i] || abs(m.lastcolors[i])==2) && continue
        push!(v.selected,i)
        wake!(v,i)
        s = r.contrarians[i] ? -direction : direction
        r.moves[i] = s
        event.sells[h] += s<0
        event.buys[h] += s>0
    end
    return r.moves
end

# Evaluate the five-state rule using the same half-away rounding as the original implementation.
@inline function policy(m,i,s,seen,d)
    bin = sign(seen)*div(abs(seen)+(d>>1),max(1,d)) # include invisible links in the divisor
    @inbounds return s+DIGITS[1+m.rules[i,s+2],bin+3] # states and bins start at −1 and −2
end

# Keep the initial action for a new cell. Independently sample only the repeated nonzero inputs.
@inline function decide_repeat(m,v,i,s,seen,d)
    bin = sign(seen)*div(abs(seen)+(d>>1),max(1,d)) # half ties round away from zero
    a = DIGITS[1+m.rules[i,s+2],bin+3] # existing policy action
    (bin==0 || isnothing(v.counts)) && return s+a
    bit = UInt16(1) << (5*(s+1)+bin+2) # fifteen private cells fit in one word
    visit = 1+!iszero(v.used[i]&bit)
    v.used[i] |= bit
    field = v.fields[i]

    # Use a dedicated random stream on each venue, keeping current news out of the birth probabilities.
    if v.redraw && visit==2
        u = rand(v.innovation)
        a = u<v.cdf[field,bin+3,1] ? -1 : u<v.cdf[field,bin+3,2] ? 0 : 1
    end
    phase = 1+(m.steps>=DAY_TWO_CLOSE) # m.steps counts completed seconds
    v.counts[field,bin+3,a+2,visit,phase] += 1
    return s+a
end

# Apply queue priority and post-trade resets before any ordinary policy decision.
@inline function transition!(m,reset,moves,v,i,seen,d)
    @inbounds begin
        s = m.lastcolors[i]
        waiting = m.waiting[i]
        x = waiting ? s : abs(s)==2 ? sign(s)*reset[i] :
            moves[i]==0 ? decide_repeat(m,v,i,s,seen,d) : s+Int(moves[i])
        m.colors[i] = x

        # Only reset decisions following an actual fill are nonzero.
        if abs(s)==2
            reset[i] = 0
        end

        # The broker checks budgets against the opening quotes before accepting orders.
        if abs(x)==2 && !waiting
            push!(v.ready,i)
        end
        return x
    end
end

# Read neighbors synchronously, including the displayed states of all nonlisteners.
function sparse_update!(m,reset,moves,v)
    empty!(v.ready)

    # All listeners have a fixed set of directed links with independent observation probabilities.
    @inbounds for j in eachindex(v.people)
        i = v.people[j]
        a,b = v.offset[j],v.offset[j+1]
        seen = 0

        # Consume one draw for every observed link in the stored graph, including hidden neighbors.
        for k in a:b-1
            seen += ifelse(rand(m.attentionrng)<v.weights[k],m.lastcolors[v.links[k]],0)
        end
        transition!(m,reset,moves,v,i,seen,b-a)
    end
    write_idx = 0

    # Interior nonlisteners follow a deterministic map until the next headline or replacement.
    @inbounds for i in v.live
        s = m.lastcolors[i]
        x = transition!(m,reset,moves,v,i,0,0)

        # If two ordinary updates take s to x and back to s, buffer swaps alone advance the cycle.
        if abs(s)<2 && abs(x)<2 && moves[i]==0 && (x==s || policy(m,i,x,0,0)==s)
            v.sleeping[i] = true
        else
            write_idx += 1
            v.live[write_idx] = i
        end
    end
    resize!(v.live,write_idx)
end

# Reproduce all archived draws, including those for investors who ignore the social signal.
function replay_update!(m,reset,moves,v,orders)
    empty!(v.ready)

    # Consume the dense attention stream in exact seat order.
    for i in eachindex(m.cash)
        links = m.graph.followed[i]
        weights = m.graph.attention[i]
        seen = 0

        # Hold the original draws fixed when checking the acceleration.
        for k in eachindex(links)
            seen += ifelse(rand(m.attentionrng)<weights[k],m.lastcolors[links[k]],0)
        end
        v.access[i] || continue
        transition!(m,reset,moves,v,i,seen,length(links))
    end
    write_idx = 0

    # Apply the sparse two-cycle rule to nonlisteners while replaying every archived news draw.
    for i in eachindex(moves)
        moves[i]!=0 && wake!(v,i)
    end

    # Check the same sleep condition used by the accelerated path.
    for i in v.live
        s = m.lastcolors[i]
        x = transition!(m,reset,moves,v,i,0,0)

        # Endpoints always need an explicit update for the queue or the after-fill policy.
        if abs(s)<2 && abs(x)<2 && moves[i]==0 && (x==s || policy(m,i,x,0,0)==s)
            v.sleeping[i] = true
        else
            write_idx += 1
            v.live[write_idx] = i
        end
    end
    resize!(v.live,write_idx)

    # Supply the original broker with all endpoint intentions in its own format.
    for i in eachindex(orders)
        x = m.colors[i]
        orders[i] = abs(x)==2 ? sign(x) : 0
    end
end

# Update conservative lower bounds for the exit check after all fills.
function publish_size!(m,v,t,price)
    empty!(v.births)
    m.colors,m.lastcolors = m.lastcolors,m.colors # lastcolors now holds all newly displayed states
    n = length(m.cash)

    # A block can be skipped only if no resident can have exhausted cash or shares.
    @inbounds for j in eachindex(v.low)
        v.low[j]>=price && continue
        bound = Inf

        # Rescan flagged seats in their original order. Newborns draw independent policies.
        for i in (j-1)*CHUNK+1:min(j*CHUNK,n)
            if m.holdings[i]<1 || m.cash[i]<price
                SGM._enter!(m,i,t,price)
                push!(v.births,i)
                wake!(v,i)
            end
            bound = min(bound,m.cash[i])
        end
        v.low[j] = bound
    end

    # Remove any pending order left by an exiting investor.
    if !isempty(v.births)

        # Each queue retains its relative age and arrival priority.
        for q in (m.buyqueue,m.sellqueue)
            filter!(o->m.born[o.trader]!=t,q.items)
        end
    end
    m.steps = t
    return length(v.births)
end
