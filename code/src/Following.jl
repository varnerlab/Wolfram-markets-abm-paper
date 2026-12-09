# Following.jl — followers take shared advice or copy the orders of a leader.
#
# The types are in Types.jl (FollowingProtocol, FollowingPopulation,
# FollowingObserver) and their builders are in Factory.jl.

using SHA # sha256, for the hash of the market when following starts

# The columns of FollowingObserver.trajectory, one row per step.
const FOLLOWING_TRAJECTORY_COLUMNS = (
    :buy_fraction, :sell_fraction, :follower_buy_fraction, :follower_sell_fraction,
    :nonfollower_sell_fraction, :source_active_fraction, :source_agreement,
    :source_active_agreement, :price,
);

"""
    following_seed(seed::Integer, replicate::Integer, namespace::Integer, key::Integer = 0) -> UInt64

Compute the seed of one random number generator of a following study. These
generators are separate from the generator that sets up the market.

### Arguments
- `seed`: the seed of the run.
- `replicate`: the number of the replicate.
- `namespace`: what the generator is for (`1` leaders, `2` followers, `3` shared advice, `4` independent advice).
- `key = 0`: which generator within the namespace, for example the number of an advice source.

### Returns
- The seed of the generator.
"""
function following_seed(seed::Integer, replicate::Integer, namespace::Integer, key::Integer = 0)

    for value in (seed, replicate, namespace, key)
        if value < 0
            throw(ArgumentError("following random keys must be nonnegative"));
        end
    end

    # Mix the four numbers, one after the other -
    x = _splitmix64(UInt64(seed));
    for value in (replicate, namespace, key)
        x = _splitmix64(xor(x, UInt64(value)));
    end
    return x;
end

"""
    _draw_advice(rng) -> Int8

Draw the advice of one source: buy (`+1`) with probability 0.25, hold (`0`)
with probability 0.5, and sell (`-1`) with probability 0.25.
"""
function _draw_advice(rng)
    u = rand(rng);
    if u < 0.25
        return Int8(1);
    end
    if u < 0.75
        return Int8(0);
    end
    return Int8(-1);
end

"""
    following_active(p, t) -> Bool

Say whether following is active at step `t`: after the first `p.pre` steps, for
`p.stop_after` steps.
"""
function following_active(p, t)
    return p.mode != :none && t > p.pre && t - p.pre <= p.stop_after;
end

"""
    following_fingerprint(grid, books, price, mu, sigma, dealer) -> String

Compute a hash of the market: the grid, the cash, shares, and average cost of
every trader, the share price, its moving average and moving deviation, and the
dealer's cash and shares. Two runs with the same hash are in the same state.
"""
function following_fingerprint(grid, books, price, mu, sigma, dealer)
    io = IOBuffer();
    write(io, grid);
    write(io, books.cash);
    write(io, books.shares);
    write(io, books.avg_cost);
    write(io, [price, mu, sigma, dealer.cash, Float64(dealer.inventory)]);
    return bytes2hex(sha256(take!(io)));
end

"""
    market_trace(o::FollowingObserver) -> MyOrderTrace

Return the record in which the simulator writes the orders of each step.
"""
function market_trace(o::FollowingObserver)
    return o.trace;
end

"""
    market_initialize!(o::FollowingObserver, config, grid, books, edges, dealer)

Start a run: list the seats of all traders, the interior traders first and then
the technical traders along the edge.
"""
function market_initialize!(o::FollowingObserver, config, grid, books, edges, dealer)

    if o.initialized == true
        throw(ArgumentError("use a fresh observer for each simulation"));
    end
    if !(config === o.config)
        throw(ArgumentError("observer belongs to a different configuration"));
    end

    linear = LinearIndices(grid);
    edge_ids = Int64[];
    for edge in edges
        push!(edge_ids, linear[edge[1], edge[2]]);
    end
    o.trader_ids = vcat(o.population.interior, edge_ids);
    o.initialized = true;
    return nothing;
end

"""
    market_before_step!(o::FollowingObserver, t, grid, books, price, mu, sigma, dealer)

Set the intentions of the followers before the orders of step `t`.

With advice, each follower takes the advice of its source. A source keeps its
advice with probability `persistence` and otherwise draws new advice. With
copying, each follower repeats the order that its leader wanted (or the order
that was filled) `lag` steps earlier. The function also records the wealth of
every trader when following starts, and 500 steps earlier for the choice of
the winning leaders.
"""
function market_before_step!(o::FollowingObserver, t, grid, books, price, mu, sigma, dealer)

    if t != o.last_step + 1
        error("observer steps must be consecutive");
    end
    p = o.protocol;
    pop = o.population;

    # Wealth 500 steps before following starts, used to rank the leaders -
    if t == max(1, p.pre - 499)
        for id in o.trader_ids
            o.rank_value[id] = books.cash[id] + books.shares[id] * price;
        end
    end

    # Following starts at this step -
    if t == p.pre + 1
        o.start_fingerprint = following_fingerprint(grid, books, price, mu, sigma, dealer);
        for id in o.trader_ids
            value = books.cash[id] + books.shares[id] * price;
            o.start_value[id] = value;
            o.peak_value[id] = value;
        end

        # Winners: follow the leaders with the highest returns over the last 500
        # steps. The pool was put in a random order before the run, and that order breaks ties.
        if p.leader_selection == :winners
            scores = Float64[];
            for id in pop.leaders
                if o.rank_value[id] > 0
                    push!(scores, o.start_value[id] / o.rank_value[id] - 1);
                else
                    push!(scores, -Inf);
                end
            end
            ranking = sortperm(scores; rev = true, alg = MergeSort);
            o.selected_leaders = ranking[1:p.sources];
        end
    end

    # Set the intentions of the followers -
    if following_active(p, t) && !isempty(pop.followers)
        if p.mode == :advice

            # After the first step, each source may draw new advice -
            if t > p.pre + 1
                for k in eachindex(o.source_states)
                    if rand(o.source_rngs[k]) >= p.persistence
                        o.source_states[k] = _draw_advice(o.source_rngs[k]);
                    end
                end
            end

            # Advice +1 is Buy (0), advice 0 is Hold (1), advice -1 is Sell (2) -
            for j in eachindex(pop.followers)
                id = pop.followers[j];
                event = o.source_states[pop.source_of[j]];
                if p.reverse_advice == true
                    event = -event;
                end
                grid[id] = 1 - event;
            end
        else

            # Copy the order of the leader from `delay` steps ago -
            for j in eachindex(pop.followers)
                id = pop.followers[j];
                source = o.selected_leaders[pop.source_of[j]];
                observed_step = t - o.delays[j];
                event = Int8(0);
                if observed_step >= 1
                    if !isnothing(o.replay)
                        event = o.replay[source, observed_step];
                    elseif p.mode == :copy_filled
                        event = o.filled_history[source, mod1(observed_step, p.lag)];
                    else
                        event = o.desired_history[source, mod1(observed_step, p.lag)];
                    end
                end
                grid[id] = 1 - event;
            end
        end
    end

    # Optional recording of the grid -
    if !isnothing(o.state_tape)
        for id in eachindex(grid)
            o.state_tape[id, t] = grid[id];
        end
    end
    return nothing;
end

"""
    market_ca_step(o::FollowingObserver, t, grid, world, agents, major) -> Array{Int64,2}

Update the intentions of the traders at step `t`. With `masked_states`, a
trader that is not a follower reads the recorded intention of a follower
neighbor in place of that follower's intention on the grid.
"""
function market_ca_step(o::FollowingObserver, t, grid, world, agents, major)

    next = _ca_step(grid, world, agents, major);
    if !isnothing(o.masked_states) && following_active(o.protocol, t)
        if !isnothing(world)
            throw(ArgumentError("masked following requires the homogeneous baseline"));
        end

        nr, nc = size(grid);
        for c in 2:nc-1
            for r in 2:nr-1
                id = r + (c - 1) * nr;
                if o.follower_mask[id] == true
                    continue;
                end

                # Sum the intentions of the upper, lower, left, and right neighbors -
                s = 0;
                for neighbor in (id - 1, id + 1, id - nr, id + nr)
                    if o.follower_mask[neighbor] == true
                        s += o.masked_states[neighbor, t];
                    else
                        s += grid[neighbor];
                    end
                end
                next[id] = major.rule[s];
            end
        end
    end
    return next;
end
