# Load the existing two-exchange experiment without changing the market or routing code.
include(joinpath(@__DIR__, "neighbor-color-recovery.jl"))
using SHA

# Use one results directory for ordinary trading, paired markets and the supplementary studies.
const TIMING_ROOT = joinpath(@__DIR__, "results", "policy-timing", "julia-$(VERSION)")
const TIMING_LOCK = "7b9849fb375d80f442a46d0265629ab15eb16917b9f923c2c6c9377d11cac031"
const TIMING_POLICIES = (reference=ROUTED_AFTER_FILL,
    neutral=AfterFillPolicy(stay=0, neutral=1, reverse=0),
    reverse=AfterFillPolicy(stay=0, neutral=0, reverse=1))

"""
    timingcopy(state, event, policy)

Copy both exchanges and their complete history before assigning a policy for future fills.

### Arguments
The parent state and news event share the current trading clock. Supply an AfterFillPolicy.

### Returns
The copied state and event. The two market objects and random streams belong to the copy.

### Example
Use `timingcopy(state, event, TIMING_POLICIES.neutral)` to start the neutral branch.

### Throws
Assertions reject a changed queue, a lost decision or a shared mutable market.
"""
function timingcopy(state, event, policy)

    # Preserve the broker, pending decisions, arrival ranks and all random streams.
    branch, news = deepcopy((state, event))
    p = branch.pilot
    pilot = TwoExchangePilot(p.markets, p.order_rng, p.reset_rng, p.resets, p.order_size, policy)
    @assert p.resets == state.pilot.resets && p.order_rng == state.pilot.order_rng
    @assert p.reset_rng == state.pilot.reset_rng && branch.shocks == state.shocks
    @assert branch.prepare!.idle_shares == state.prepare!.idle_shares
    @assert branch.prepare!.idle_shares !== state.prepare!.idle_shares

    # Each copy must retain the last fill at every seat without sharing subsequent updates.
    for (source, copied) in zip(state.last_fill, branch.last_fill)
        @assert source == copied && source !== copied
    end

    # The fork changes no existing trader, dealer or waiting order.
    for (a, b) in zip(state.pilot.markets, p.markets)
        @assert a !== b && a.dealer !== b.dealer && a.steps == b.steps
        @assert a.dealer.cash == b.dealer.cash && a.dealer.shares == b.dealer.shares
        @assert a.cash == b.cash && a.holdings == b.holdings && a.born == b.born
        @assert a.lastcolors == b.lastcolors && a.colors == b.colors && a.waiting == b.waiting
        @assert a.graph.followed == b.graph.followed && a.graph.followed !== b.graph.followed
        @assert a.buyqueue.items == b.buyqueue.items && a.sellqueue.items == b.sellqueue.items
    end
    return merge(branch, (; pilot)), news
end

"""
    timingshares(state)

Count physical shares at each dealer, including the reserve account.

### Arguments
Supply the current two-exchange state.

### Returns
One integer balance per dealer.

### Example
Use `timingshares(state)` before and after a trading step.

### Throws
Fractional shares cause an inexact conversion.
"""
function timingshares(state)

    # A transfer to the quoted inventory leaves total dealer holdings unchanged.
    a, b = state.pilot.markets
    idle = state.prepare!.idle_shares
    return (Int(a.dealer.shares + idle[1]), Int(b.dealer.shares + idle[2]))
end

# These buffers retain the identity of each customer before exits and the dealers' pre-trade cash.
struct TimingLedger
    customer_cash::NTuple{2, Vector{Float64}}
    holdings::NTuple{2, Vector{Int}}
    dealers::Vector{Float64}
end

"""
    (ledger::TimingLedger)(home, market, orders, resets, t)

Take a balance snapshot after dealer shocks and posting, before any executions.

### Arguments
The routing callback supplies the home venue, its traders, their decisions and the second.

### Returns
Updates only the audit buffers and returns nothing.

### Example
Pass the ledger as the observe_decisions argument of size_step!.

### Throws
An incorrectly sized buffer fails the copy.
"""
function (ledger::TimingLedger)(home, market, orders, resets, t)

    # Both venues finish order preparation before the first order trades.
    copyto!(ledger.customer_cash[home], market.cash)
    copyto!(ledger.holdings[home], market.holdings)
    ledger.dealers[home] = market.dealer.cash
    return nothing
end

"""
    timingsegment!(state, news, seed, graph, arm, phase, name, observers, last_trade, prior_close)

Measure one period, including order counts, repeat submissions and dealer holdings.

### Arguments
Use the copied market and news event, path identifiers, phase, policy and observation arrangement.
Prices specify the last transaction before the branch and the shared previous close.

### Returns
A row for each minute. The state advances to the end of the specified phase.

### Example
Use phase "report" for minutes 1 through 60 and "recovery" for minutes 61 through 180.

### Throws
Checks reconcile trades with both dealers and surviving customers at every step.
"""
function timingsegment!(state, news, seed, graph, arm, phase, name, observers, last_trade, prior_close)

    # Restore the observation arrangement at the selected boundary.
    minutes = 1:60
    if phase == "recovery"
        minutes = 61:180
    end
    sampler = nothing

    # The two matched news branches use the same new contacts in the same second.
    if observers == "sampled"
        sampler = colorsources(state, seed)
    end
    markets = state.pilot.markets
    a, b = markets
    @assert a.steps == b.steps == DAY_TWO_CLOSE + 60 * (first(minutes)-1)
    @assert state.submission_clock === nothing && state.pilot.order_size == 1
    ledger = TimingLedger((copy(a.cash), copy(b.cash)), (Int.(a.holdings), Int.(b.holdings)), zeros(2))
    submissions = (MyOrderModel[], MyOrderModel[])
    prior = timingshares(state)
    rows = NamedTuple[]

    # A pending order may have been submitted several seconds before this copy was made.
    boundary = a.steps
    recent = state.last_fill

    # Record the first minute after the fork without changing the inherited choices.
    for minute in minutes
        buys = sells = placed = repeats = repeated_fills = inherited = inherited_repeated_fills = 0
        start_a, start_b = prior

        # Keep one chronological sequence of executions across the two dealers.
        for second in 1:60
            t = DAY_TWO_CLOSE + 60 * (minute-1) + second # absolute simulation clock
            empty!(submissions[1])
            empty!(submissions[2])

            # Change only the identities of the observed traders.
            if sampler !== nothing
                sampler(markets)
            end
            step = size_step!(state, t, news; submissions, max_news_probability=news.max_probability,
                observe_decisions=ledger)
            @assert length(submissions[1])+length(submissions[2]) == step.submitted_buys+step.submitted_sells

            # A repeat order belongs to a surviving customer who traded in the preceding second.
            for home in 1:2, order in submissions[home]
                @assert order.step == t
                placed += 1
                repeats += Int(recent[home][order.trader] == t-1) # submitted one second after a fill
            end
            da = db = 0
            arrival = (0, 0)

            # Match every customer execution to the chosen dealer and its original queue position.
            for trade in step.fills
                h, i, side = trade.home, trade.trader, trade.side
                market = markets[h]
                @assert trade.quantity == 1 && abs(side) == 1 && trade.submitted <= t
                @assert arrival < (trade.submitted, trade.rank)
                arrival = (trade.submitted, trade.rank)
                last_trade = trade.price
                buys += Int(side > 0)
                sells += Int(side < 0)

                # Classify by submission time, then count the execution in the minute it filled.
                pending_at_copy = trade.submitted <= boundary
                rapid = trade.submitted == recent[h][i] + 1 # compare with the same investor's prior fill
                inherited += Int(pending_at_copy)
                repeated_fills += Int(rapid)
                inherited_repeated_fills += Int(pending_at_copy && rapid)
                ledger.dealers[trade.venue] += side * last_trade

                # Dealer inventory changes have the opposite sign to the customer trade.
                if trade.venue == 1
                    da -= side
                else
                    db -= side
                end

                # A new resident never inherits the previous resident's last execution.
                if market.born[i] == t
                    recent[h][i] = 0
                    @assert market.holdings[i] == market.startholdings && market.lastcolors[i] == 0
                else
                    @assert market.holdings[i] == ledger.holdings[h][i] + side
                    @assert market.cash[i] == ledger.customer_cash[h][i] - side * last_trade
                    recent[h][i] = t
                end
            end

            # Reconcile the cash and stock ledgers before the next round of dealer shocks.
            current = timingshares(state)
            @assert current == (prior[1]+da, prior[2]+db)
            @assert ledger.dealers[1] == a.dealer.cash && ledger.dealers[2] == b.dealer.cash
            prior = current
        end

        # Store minute totals alongside the actual last trade, carrying it through empty minutes.
        @assert sum(prior)-start_a-start_b == sells-buys
        @assert inherited_repeated_fills <= min(inherited, repeated_fills)
        push!(rows, (; graph, seed, arm, phase, policy=name, observers, minute, prior_close,
            price=last_trade, purchases=buys, sales=sells, placed, repeats, repeated_fills, inherited, inherited_repeated_fills,
            start_a, start_b, end_a=prior[1], end_b=prior[2]))
    end
    return DataFrame(rows)
end

"""
    policybranches!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

Compare policies at the opening and again after an identical hour under the reference policy.

### Arguments
The established earnings driver supplies one opening, news condition, trading clock and price history.

### Returns
Six report paths and six recovery paths per news condition.

### Example
Pass policybranches! as the recovery segment of weightedpath in continuousmarket.

### Throws
A missing reference path or inconsistent clock fails an assertion.
"""
function policybranches!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

    # Take the unchanged branch first and save the complete state at the end of the report.
    @assert first(seconds) == 1 && last(seconds) >= 180*60 && state.pilot.after_fill == ROUTED_AFTER_FILL
    paths = DataFrame[]
    base, report = timingcopy(state, event, ROUTED_AFTER_FILL)
    original = timingsegment!(base, report, seed, graph, arm, "report", "reference", "fixed", last_trade, prior_close)
    push!(paths, original)
    close = last(original.price)

    # Switch only subsequent fills, leaving both saved histories untouched.
    for (key, policy) in pairs(TIMING_POLICIES), observers in ("fixed", "sampled")
        name = String(key)

        # The unchanged hour was already recorded when building the recovery state.
        if key != :reference || observers != "fixed"
            other, treatment = timingcopy(state, event, policy)
            push!(paths, timingsegment!(other, treatment, seed, graph, arm, "report", name,
                observers, last_trade, prior_close))
        end

        # Every recovery starts with the same filled and pending orders within its news arm.
        post, treatment = timingcopy(base, report, policy)
        push!(paths, timingsegment!(post, treatment, seed, graph, arm, "recovery", name,
            observers, close, prior_close))
    end
    @assert base.pilot.markets[1].steps == DAY_TWO_CLOSE + NEWS_HOUR
    return vcat(paths...)
end

# All policy experiments use the same public feed on both exchanges from the first second.
if abspath(PROGRAM_FILE) == @__FILE__
    include(joinpath(@__DIR__, "continuous-news.jl"))
    @assert !isempty(ARGS)

    # The same implementation handles the ordinary fits, boundary checks and paired comparison.
    for group in ARGS
        continuousstudy(group)
    end
end
