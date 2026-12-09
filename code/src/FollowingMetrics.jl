# FollowingMetrics.jl — measurements of a following study: orders and wealth.

"""
    following_ratio(n, d) -> Float64

Divide `n` by `d`, and return `NaN` when `d` is zero.
"""
function following_ratio(n, d)
    if d == 0
        return NaN;
    end
    return n / d;
end

"""
    _first_index_at_or_above(x, level) -> Union{Nothing,Int64}

Return the index of the first entry of `x` that is at least `level`, or
`nothing` when no entry is.
"""
function _first_index_at_or_above(x, level)
    for i in eachindex(x)
        if x[i] >= level
            return i;
        end
    end
    return nothing;
end

"""
    _finite_mean(v) -> Float64

Compute the mean of the finite entries of `v`, or `NaN` when no entry is finite.
"""
function _finite_mean(v)
    finite_values = Float64[];
    for value in v
        if isfinite(value)
            push!(finite_values, value);
        end
    end
    if isempty(finite_values)
        return NaN;
    end
    return mean(finite_values);
end

"""
    market_after_execution!(o::FollowingObserver, t, grid, books, price, counts, dealer)

Record step `t` after its orders are settled: the orders of the leaders, the
Buy and Sell fractions of all interior traders, of the followers, and of the
other traders, how much the advice sources agree, and the orders and the
wealth of every trader since following started.
"""
function market_after_execution!(o::FollowingObserver, t, grid, books, price, counts, dealer)

    p = o.protocol;
    pop = o.population;
    trace = o.trace;

    # Keep the last `lag` orders of each leader, for the followers to copy -
    for k in eachindex(pop.leaders)
        id = pop.leaders[k];
        desired = trace.desired[id];
        filled = trace.filled[id];
        o.desired_history[k, mod1(t, p.lag)] = desired;
        o.filled_history[k, mod1(t, p.lag)] = filled;
        if !isnothing(o.desired_tape)
            o.desired_tape[k, t] = desired;
        end
        if !isnothing(o.filled_tape)
            o.filled_tape[k, t] = filled;
        end
    end

    # Count the traders that want to buy and to sell -
    nb = 0;
    ns = 0;
    for id in pop.interior
        order = trace.desired[id];
        if order == 1
            nb += 1;
        end
        if order == -1
            ns += 1;
        end
    end
    fb = 0;
    fs = 0;
    for id in pop.followers
        if trace.desired[id] == 1
            fb += 1;
        end
        if trace.desired[id] == -1
            fs += 1;
        end
    end
    other_sell = 0;
    for id in pop.others
        if trace.desired[id] == -1
            other_sell += 1;
        end
    end

    N = length(pop.interior);
    M = length(pop.followers);
    o.trajectory[t, 1] = nb / N;
    o.trajectory[t, 2] = ns / N;
    o.trajectory[t, 3] = following_ratio(fb, M);
    o.trajectory[t, 4] = following_ratio(fs, M);
    o.trajectory[t, 5] = following_ratio(other_sell, length(pop.others));
    o.trajectory[t, 9] = price;

    # How many sources call for a trade, and how often two sources agree -
    if following_active(p, t) && M > 0

        # With advice, one event per source. With copying, the order of one
        # follower per source, or of every follower when the lags are staggered.
        b = 0;
        s = 0;
        k = 0;
        if p.mode == :advice
            k = length(o.source_states);
            for event in o.source_states
                if event == 1
                    b += 1;
                end
                if event == -1
                    s += 1;
                end
            end
        else
            k = length(pop.weights);
            if p.staggered == true
                k = length(pop.followers);
            end
            for j in 1:k
                event = trace.desired[pop.followers[j]];
                if event == 1
                    b += 1;
                end
                if event == -1
                    s += 1;
                end
            end
        end
        z = k - b - s;
        o.trajectory[t, 6] = following_ratio(b + s, k);
        o.trajectory[t, 7] = following_ratio(b * (b - 1) + s * (s - 1) + z * (z - 1), k * (k - 1));
        o.trajectory[t, 8] = following_ratio(b * (b - 1) + s * (s - 1), (b + s) * (b + s - 1));
    end

    # Orders and wealth of every trader since following started -
    if t > p.pre
        for id in o.trader_ids
            d = trace.desired[id];
            e = trace.eligible[id];
            f = trace.filled[id];
            if d == 1
                o.order_counts[id, 1] += 1;
                o.buy_steps[id] += 1;
            end
            if d == -1
                o.order_counts[id, 2] += 1;
                o.sell_steps[id] += 1;
            end
            if e == 1
                o.order_counts[id, 3] += 1;
            end
            if e == -1
                o.order_counts[id, 4] += 1;
            end
            if f == 1
                o.order_counts[id, 5] += 1;
            end
            if f == -1
                o.order_counts[id, 6] += 1;
            end

            value = books.cash[id] + books.shares[id] * price;
            o.peak_value[id] = max(o.peak_value[id], value);
            if o.peak_value[id] > 0
                o.max_drawdown[id] = max(o.max_drawdown[id], 1 - value / o.peak_value[id]);
            else
                o.max_drawdown[id] = NaN;
            end
            o.final_value[id] = value;
        end
    end
    o.last_step = t;
    return nothing;
end

"""
    following_cohort(o::FollowingObserver, ids::AbstractVector{<:Integer}) -> NamedTuple

Summarize a group of traders after a run.

### Arguments
- `o`: the observer of the run.
- `ids`: the seats of the traders in the group.

### Returns
- A named tuple with the number of traders `n`; the mean, 10th percentile,
  median, and 90th percentile of their returns since following started; their
  mean largest fall in wealth; the mean fractions of steps in Sell and in Buy;
  the numbers of desired, affordable (`eligible`), and filled (`executed`)
  buys and sells; the orders that the traders could not afford (`suppressed`);
  the affordable orders that were not filled (`rejected`); the fraction of
  affordable sells that were not filled (`sell_rejection`); and the fraction of
  desired orders that were filled (`fill_rate`).
"""
function following_cohort(o::FollowingObserver, ids::AbstractVector{<:Integer})

    n = length(ids);
    post = o.config.steps - o.protocol.pre;

    # Return of each trader since following started -
    returns = Float64[];
    for id in ids
        if o.start_value[id] > 0
            push!(returns, o.final_value[id] / o.start_value[id] - 1);
        else
            push!(returns, NaN);
        end
    end

    # Add up the order counts of the group -
    desired_b = 0;
    desired_s = 0;
    eligible_b = 0;
    eligible_s = 0;
    filled_b = 0;
    filled_s = 0;
    for id in ids
        desired_b += o.order_counts[id, 1];
        desired_s += o.order_counts[id, 2];
        eligible_b += o.order_counts[id, 3];
        eligible_s += o.order_counts[id, 4];
        filled_b += o.order_counts[id, 5];
        filled_s += o.order_counts[id, 6];
    end

    # Statistics of the returns, which need at least one trader -
    mean_return = NaN;
    return_q10 = NaN;
    return_median = NaN;
    return_q90 = NaN;
    mean_drawdown = NaN;
    if n != 0
        mean_return = mean(returns);
        return_q10 = quantile(returns, 0.1);
        return_median = median(returns);
        return_q90 = quantile(returns, 0.9);
        mean_drawdown = mean(o.max_drawdown[ids]);
    end

    return (n = n, mean_return = mean_return, return_q10 = return_q10,
        return_median = return_median, return_q90 = return_q90, mean_drawdown = mean_drawdown,
        mean_sell = following_ratio(sum(o.sell_steps[ids]), n * post),
        mean_buy = following_ratio(sum(o.buy_steps[ids]), n * post),
        desired_buys = desired_b, desired_sells = desired_s,
        eligible_buys = eligible_b, eligible_sells = eligible_s,
        executed_buys = filled_b, executed_sells = filled_s,
        suppressed_buys = desired_b - eligible_b, suppressed_sells = desired_s - eligible_s,
        rejected_buys = eligible_b - filled_b, rejected_sells = eligible_s - filled_s,
        sell_rejection = following_ratio(eligible_s - filled_s, eligible_s),
        fill_rate = following_ratio(filled_b + filled_s, desired_b + desired_s));
end

"""
    following_market(o::FollowingObserver, result) -> NamedTuple

Summarize the market of a run after following starts.

### Arguments
- `o`: the observer of the run.
- `result`: the output of `simulate` for the same run.

### Returns
- A named tuple with `transitioned` (whether a Sell majority formed), `onset`
  (the number of steps after following started at which it formed, or
  `missing`), `buy_majority`, the mean and peak Sell fraction, the largest
  price fall, the mean Buy fraction, the standard deviation of the Buy fraction
  minus the Sell fraction, the order totals of all traders, the mean activity
  and agreement of the advice sources, and the dealer's final cash and shares.
"""
function following_market(o::FollowingObserver, result)

    pre = o.protocol.pre;
    post = pre+1:o.config.steps;
    sell = o.trajectory[post, 2];
    buy = o.trajectory[post, 1];
    totals = following_cohort(o, o.trader_ids);

    # The first step with a Sell majority, counted from the start of following -
    first_sell_majority = _first_index_at_or_above(sell, 0.5);
    transitioned = !isnothing(first_sell_majority);
    onset = missing;
    if transitioned == true
        onset = first_sell_majority;
    end
    buy_majority = !isnothing(_first_index_at_or_above(buy, 0.5));

    return (transitioned = transitioned, onset = onset,
        buy_majority = buy_majority, mean_sell = mean(sell), peak_sell = maximum(sell),
        maximum_drawdown = compute_max_drawdown(result.prices[pre+1:end]),
        mean_buy = mean(buy), desired_imbalance_std = std(buy .- sell),
        sell_rejection = totals.sell_rejection, fill_rate = totals.fill_rate,
        desired_buys = totals.desired_buys, desired_sells = totals.desired_sells,
        suppressed_buys = totals.suppressed_buys, suppressed_sells = totals.suppressed_sells,
        rejected_buys = totals.rejected_buys, rejected_sells = totals.rejected_sells,
        executed_buys = totals.executed_buys, executed_sells = totals.executed_sells,
        source_active = _finite_mean(o.trajectory[post, 6]),
        source_agreement = _finite_mean(o.trajectory[post, 7]),
        source_active_agreement = _finite_mean(o.trajectory[post, 8]),
        final_dealer_cash = result.final_market_maker.cash,
        final_dealer_inventory = result.final_market_maker.inventory);
end

"""
    check_following_accounting(o::FollowingObserver, r) -> Bool

Check that the order counts of the observer match the output `r` of
`simulate`, that the cash and shares of the traders plus the dealer are
conserved, and that no trader holds negative cash or shares. The function
throws an error at the first check that fails, and returns `true` otherwise.
"""
function check_following_accounting(o::FollowingObserver, r)

    post = o.protocol.pre+1:o.config.steps;
    m = following_cohort(o, o.trader_ids);

    # The order counts of the observer match the simulator's counts -
    if m.executed_buys != sum(r.executed_buys[post])
        error("order reconciliation: executed_buys");
    end
    if m.executed_sells != sum(r.executed_sells[post])
        error("order reconciliation: executed_sells");
    end
    if m.suppressed_buys != sum(r.suppressed_buys[post])
        error("order reconciliation: suppressed_buys");
    end
    if m.suppressed_sells != sum(r.suppressed_sells[post])
        error("order reconciliation: suppressed_sells");
    end
    if m.rejected_buys != sum(r.market_maker_rejected_buys[post])
        error("buy rejection mismatch");
    end
    if m.rejected_sells != sum(r.market_maker_rejected_sells[post])
        error("sell rejection mismatch");
    end

    # Cash and shares of the traders plus the dealer are conserved -
    cash = r.total_cash .+ r.market_maker_cash;
    shares = r.total_shares .+ r.market_maker_inventory;
    if !(maximum(abs.(cash .- cash[1])) <= max(1e-5, abs(cash[1]) * 1e-11))
        error("cash not conserved");
    end
    for value in shares
        if value != shares[1]
            error("shares not conserved");
        end
    end

    # No trader holds negative shares or cash -
    for id in o.trader_ids
        if !(r.final_books.shares[id] >= 0)
            error("negative trader shares");
        end
    end
    for id in o.trader_ids
        if !(r.final_books.cash[id] >= -1e-8)
            error("negative trader cash");
        end
    end
    return true;
end
