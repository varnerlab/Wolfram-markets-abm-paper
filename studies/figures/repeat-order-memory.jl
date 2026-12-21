# Test whether interrupting repeat orders changes trading after the normal clock resumes.
include(joinpath(@__DIR__, "observer-participation.jl"))

const MEMORY_ROOT = joinpath(dirname(PARTICIPATION_ROOT), "repeat-order-memory")
const MEMORY_CUTOFF = WINDOW_START + 15 * 60 # last fill subject to the temporary delay
const LATE_ENTRY = WINDOW_START + 30 * 60 # exclude the first half hour from the primary analysis
const MEMORY_END = WINDOW_START + WINDOW_MINUTES * 60
const MEMORY_SCHEDULES = (normal=WINDOW_START, sustained=MEMORY_END, temporary=MEMORY_CUTOFF)

# Identify a person by home venue, seat and birth second, including traders who leave on a fill.
struct RepeatSeats
    born::Vector{Int}
    last_fill::Vector{Int}
    held_side::Vector{Int}
    last_submit::Vector{Int}
    submitted::Vector{MyOrderModel}
end

# Reset these counters after each minute, retaining the per-person history across minutes.
Base.@kwdef mutable struct RepeatMinute
    orders::Int = 0
    active::Int = 0
    late_active::Int = 0
    late_seconds::Int = 0
    late_fills::Int = 0
    newcomer_fills::Int = 0
    next_second::Int = 0
    fifth_second::Int = 0
    held_seconds::Int = 0
    net_a::Int = 0
    net_b::Int = 0
end

# A fill fixes the next eligible submission second, even if the delay ends during the wait.
mutable struct RepeatClock
    through::Int
    seats::NTuple{2,RepeatSeats}
    minute::RepeatMinute
end

"""
    repeatseats(market, resets)

Initialize the decision history of the residents at the end of the report.
### Arguments
Use the local market and its outstanding post-fill choices.
### Returns
One record per occupied seat and a buffer for newly submitted orders.
### Example
Use `repeatseats(pilot.markets[1], pilot.resets[1])` at the fork.
### Throws
An inconsistent number of residents and choices fails the size check.
"""
function repeatseats(market, resets)

    # Recognize fills in the last shared second without applying the new delay retroactively.
    n = length(market.born)
    @assert n == length(resets)
    last_fill = WINDOW_START .* (resets .!= 0)
    return RepeatSeats(copy(market.born), last_fill, zeros(Int, n), zeros(Int, n), MyOrderModel[])
end

"""
    repeatwait(clock, filled)

Determine the minimum time from a fill to a new submission by the same person.
### Arguments
Use the assigned clock and the absolute trading second of the fill.
### Returns
Five seconds for fills inside the interruption and one otherwise.
### Example
Use `repeatwait(clock, MEMORY_CUTOFF)` on the last affected fill.
### Throws
No additional input validation is required.
"""
function repeatwait(clock, filled)

    # The intervention starts after the end of the common report history.
    if WINDOW_START < filled <= clock.through
        return 5
    end
    return 1
end

"""
    submissionopportunities!(clock::RepeatClock, home, market, orders, t)

Publish the chosen side while deferring only a continuing trader's repeat order.
### Arguments
Apply the selected schedule after the local color update and before the broker assigns limits.
### Returns
Mutates the pending decisions in place. Deferred decisions have no live order or rank.
### Example
Pass a RepeatClock to the router through the state's submission clock.
### Throws
An outstanding order or a missing post-fill side during a wait fails the decision check.
"""
function submissionopportunities!(clock::RepeatClock, home, market, orders, t)

    # Track the owner before the dealers trade and the population turns over.
    seats = clock.seats[home]
    endpoint = div(market.number_of_colors - 1, 2)
    for i in eachindex(orders)

        # A replacement inherits neither a waiting decision nor the former trader's activity.
        if seats.born[i] != market.born[i]
            seats.born[i] = market.born[i]
            seats.last_fill[i] = 0
            seats.last_submit[i] = 0
            seats.held_side[i] = 0
        end
        clock.minute.late_seconds += Int(seats.born[i] > LATE_ENTRY)
        filled = seats.last_fill[i]

        # The normal router has already drawn the stay-or-reverse decision exactly once.
        if filled == t - 1 && repeatwait(clock, filled) == 5
            @assert abs(orders[i]) == 1 && iszero(seats.held_side[i])
            seats.held_side[i] = orders[i]
        end

        # Keep the end color visible and use the current quote only when submission is allowed.
        if seats.held_side[i] != 0
            @assert !market.waiting[i] && 1 <= t - filled <= 5
            market.colors[i] = endpoint * seats.held_side[i]

            # Four intervening seconds have no order in the queue and no cancellation timer.
            if t < filled + 5
                orders[i] = 0
                clock.minute.held_seconds += 1
            else
                orders[i] = seats.held_side[i]
                seats.held_side[i] = 0
            end
        end
    end
    return nothing
end

"""
    (clock::RepeatClock)(state, t, event; max_news_probability)

Advance the original routed market and measure decisions and fills for the current minute.
### Arguments
Use a market copy with this clock installed, the trading second and the common news event.
### Returns
The original step result, with each submission and execution counted once.
### Example
Pass `advance! = clock` when calling weightedsegment!.
### Throws
An early repeat, duplicate submission or inconsistent order count fails validation.
"""
function (clock::RepeatClock)(state, t, event; max_news_probability)

    # Keep the two venues' submission records separate, including same-second executions.
    a, b = clock.seats
    empty!(a.submitted)
    empty!(b.submitted)
    step = size_step!(state, t, event; submissions=(a.submitted, b.submitted), max_news_probability)
    @assert length(a.submitted) + length(b.submitted) == step.submitted_buys + step.submitted_sells
    counts = clock.minute
    minute_start = t - mod(t - WINDOW_START - 1, 60) # first trading second of the current minute

    # Each distinct submitter counts once in a minute, even after trading on both sides.
    for seats in clock.seats, order in seats.submitted
        i = order.trader
        filled = seats.last_fill[i]
        @assert t > seats.last_submit[i] && t - filled >= repeatwait(clock, filled)
        @assert iszero(seats.held_side[i]) && order.step == t
        first_order = seats.last_submit[i] < minute_start
        counts.orders += 1
        counts.active += first_order
        counts.late_active += first_order && seats.born[i] > LATE_ENTRY
        counts.next_second += t - filled == 1
        counts.fifth_second += t - filled == 5
        seats.last_submit[i] = t
    end

    # The recorded owner predates any replacement caused by this settlement.
    for trade in step.fills
        seats = clock.seats[trade.home]
        i = trade.trader
        @assert seats.born[i] < trade.submitted <= t && trade.quantity == 1
        counts.newcomer_fills += seats.born[i] > WINDOW_START
        counts.late_fills += seats.born[i] > LATE_ENTRY
        seats.last_fill[i] = t

        # A customer sale adds a share to the executing dealer's total inventory.
        if trade.venue == 1
            counts.net_a -= trade.side
        else
            counts.net_b -= trade.side
        end
    end
    return step
end

"""
    dealerholdings(state)

Count the physical shares at each desk, including shares held in reserve.
### Arguments
Use the two exchanges and the reserve accounts in their posting rule.
### Returns
Two dealer inventories in shares.
### Example
Use `dealerholdings(state)` before and after a minute of trading.
### Throws
Nonintegral balances fail the conversion to whole shares.
"""
function dealerholdings(state)

    # Transfers between reserves and live quotes leave the desk's total unchanged.
    a, b = state.pilot.markets
    idle = state.prepare!.idle_shares
    return (Int(a.dealer.shares + idle[1]), Int(b.dealer.shares + idle[2]))
end

"""
    repeatpath(state, event, seed, graph, arm, last_trade, prior_close, sampler, schedule, through)

Run two hours from one copy of the release-end state.
### Arguments
Use the paired news and neighbor conditions, the clock name and its last affected fill second.
### Returns
Minute records of last prices, participation, dealer inventories and completed trades.
### Example
The normal schedule uses `through = WINDOW_START`.
### Throws
Inconsistent dealer flows or late-entry counts fail the minute reconciliation.
"""
function repeatpath(state, event, seed, graph, arm, last_trade, prior_close, sampler, schedule, through)

    # The wait starts with a fill after the fork. Existing orders keep their original priority.
    pilot = state.pilot
    a = repeatseats(pilot.markets[1], pilot.resets[1])
    b = repeatseats(pilot.markets[2], pilot.resets[2])
    clock = RepeatClock(through, (a, b), RepeatMinute())
    branch = merge(state, (; submission_clock=clock))
    paths = DataFrame[]
    activity = NamedTuple[]
    prior_a, prior_b = dealerholdings(branch)

    # Join each minute of trading to the activity and ownership records for that same minute.
    for m in 1:WINDOW_MINUTES
        clock.minute = RepeatMinute()
        first_second = NEWS_HOUR + 60 * (m - 1) + 1 # second on the day-three trading clock
        path = weightedsegment!(branch, event, seed, graph, arm, first_second:first_second+59,
            last_trade, prior_close; sampler, advance! = clock)
        last_trade = only(path.price)
        push!(paths, path)
        counts = clock.minute
        qa, qb = dealerholdings(branch)
        @assert qa == prior_a + counts.net_a && qb == prior_b + counts.net_b
        @assert counts.net_a + counts.net_b == only(path.sales) - only(path.purchases)
        @assert counts.late_active <= counts.active <= counts.orders
        @assert counts.late_fills <= counts.newcomer_fills <= only(path.sales) + only(path.purchases)
        push!(activity, (; schedule, elapsed=m, counts.orders, counts.active, counts.late_active,
            counts.late_seconds, counts.late_fills, counts.newcomer_fills, counts.next_second,
            counts.fifth_second, counts.held_seconds, inventory_a=qa, inventory_b=qb))
        prior_a, prior_b = qa, qb
    end
    return hcat(vcat(paths...), DataFrame(activity))
end

"""
    repeatsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

Fork the same news history into normal, sustained and temporary repeat-order schedules.
### Arguments
The optional sampler changes only the local sources of visible colors after the report.
### Returns
Three matched two-hour minute records. The caller stores the common report hour once.
### Example
Pass this callback with `observer_factory=colorsources` to weightedearnings.
### Throws
A history mismatch between the two five-second clocks fails the replay check.
"""
function repeatsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

    # All subjects enter the experiment with the same order size and post-fill policy.
    @assert first(seconds) == NEWS_HOUR + 1 && last(seconds) >= MEMORY_END - DAY_TWO_CLOSE
    @assert isnothing(state.submission_clock) && state.pilot.order_size == 1
    @assert state.pilot.after_fill == ROUTED_AFTER_FILL
    paths = DataFrame[]

    # Preserve the dealer streams, existing orders and source draws for each copy.
    for (schedule, through) in pairs(MEMORY_SCHEDULES)
        market, news, sources = deepcopy((state, event, sampler))
        path = repeatpath(market, news, seed, graph, arm, last_trade, prior_close, sources, String(schedule), through)
        push!(paths, path)
    end
    @assert paths[2][1:15, Not(:schedule)] == paths[3][1:15, Not(:schedule)]
    @assert all(iszero, paths[1].held_seconds) && all(iszero, paths[3].held_seconds[17:end])

    # Archived markets verify the one-second rule against every earlier price and trade count.
    if 48001 <= seed <= 48004
        file = joinpath(dirname(PARTICIPATION_ROOT), "wait-1", "sessions-3", "neighbor-sampling", "$graph-$seed.csv.gz")
        original = CSV.read(file, DataFrame)
        observer = "fixed"

        # The sampled branch begins after exactly the same release hour as the fixed branch.
        if sampler !== nothing
            observer = "sampled"
        end
        keep = (original.arm .== arm) .& (original.observers .== observer) .& (61 .<= original.minute .<= 180)
        common = names(original, Not(:observers))
        @assert paths[1][:, common] == original[keep, common]
    end
    return vcat(paths...)
end

# Run four historical checks before collecting the 200 new markets, balanced by graph.
if abspath(PROGRAM_FILE) == @__FILE__

    # Keep the validation seeds out of every estimate in the new study.
    @assert isempty(ARGS) || ARGS == ["replay"]
    jobs = [(RECOVERY_GRAPHS[mod1(i, 4)], 48000 + i) for i in 1:4]
    output = joinpath(MEMORY_ROOT, "replay")

    # Each seed supplies twelve matched paths, with all clocks sharing the same two-day warmup.
    if isempty(ARGS)
        jobs = [(RECOVERY_GRAPHS[mod1(i, 4)], 57000 + i) for i in 1:200]
        output = joinpath(MEMORY_ROOT, "experiment")
    end
    weightedearnings(; background_check=true, markets=jobs, cadence_output=output,
        observer_factory=colorsources, recovery_segment! = repeatsegment!)
end
