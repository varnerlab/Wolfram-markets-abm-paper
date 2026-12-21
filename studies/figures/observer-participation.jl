# Replay the post-earnings volume comparison and follow each person through order submission and settlement.

# The continuous-news comparison already loaded this market implementation.
if !isdefined(@__MODULE__, :ColorSourceSampler)
    include(joinpath(@__DIR__, "neighbor-color-recovery.jl"))
end

const PARTICIPATION_ROOT = joinpath(@__DIR__, "results", "observer-recovery", "julia-$(VERSION)", "participation")
const WINDOW_START = DAY_TWO_CLOSE + NEWS_HOUR # final second before the two-hour observation window
const WINDOW_MINUTES = 120

# Count events for one person on one side of the market, including orders open at either boundary.
Base.@kwdef mutable struct SideActivity
    crossings::Int = 0
    decisions::Int = 0
    submissions::Int = 0
    following_fill::Int = 0
    after_previous_fill_in_window::Int = 0
    active_minutes::Int = 0
    first_order_of_person_minute::Int = 0
    latest_order_minute::Int = 0
    fills_a::Int = 0
    fills_b::Int = 0
    postfill_fills::Int = 0
    carried_orders::Int = 0
    carried_fills::Int = 0
    still_open::Int = 0
end

struct ResidentActivity
    home::Int
    seat::Int
    born::Int
    sell::SideActivity
    buy::SideActivity
end

struct ParticipationTape
    people::Vector{ResidentActivity}
    current::NTuple{2,Vector{ResidentActivity}}
    following_fill::NTuple{2,BitVector}
    queued_after_fill::NTuple{2,BitVector}
    order_keys::NTuple{2,Vector{Tuple{Int,Int,Int}}}
    submitted::NTuple{2,Vector{MyOrderModel}}
    destinations::Vector{Int}
end

"""
    activityside(person, side)

Select the counts for a trader selling to or buying from a dealer.

### Arguments
The signed side is negative for sales and positive for purchases.
### Returns
The trader's mutable counts for the requested side.
### Example
Use `activityside(person, -1)` for sales.
### Throws
A side other than minus or plus one fails the assertion.
"""
function activityside(person, side)

    # Interpret side from the customer's point of view at both exchanges.
    if side == -1
        return person.sell
    end
    @assert side == 1
    return person.buy
end

"""
    ParticipationTape(markets)

Start one record per resident and enter all outstanding limit orders in the opening balance.

### Arguments
The two local markets are observed after the last second of the report.
### Returns
Separate current residents and order identities for the seats of each exchange.
### Example
Construct a tape from `state.pilot.markets` at the observer fork.
### Throws
An opening order assigned to a resident who has already departed fails the birth-time check.
"""
function ParticipationTape(markets)

    # Store the resident who will make the next decision at each seat.
    people = ResidentActivity[]
    current = ([ResidentActivity(1, s, b, SideActivity(), SideActivity()) for (s,b) in pairs(markets[1].born)],
        [ResidentActivity(2, s, b, SideActivity(), SideActivity()) for (s,b) in pairs(markets[2].born)])
    tape = ParticipationTape(people, current, (falses(length(current[1])), falses(length(current[2]))),
        (falses(length(current[1])), falses(length(current[2]))),
        (fill((-1,-1,-1), length(current[1])), fill((-1,-1,-1), length(current[2]))),
        (MyOrderModel[], MyOrderModel[]), zeros(Int, 3))

    # Orders already waiting at the fork can trade during the window without a new submission.
    for (home, market) in pairs(markets)
        append!(people, current[home])

        # Retain side and original time and rank when the broker revisits a carried order.
        for queue in (market.buyqueue, market.sellqueue), order in queue.items
            person = current[home][order.trader]
            @assert person.born < order.step <= WINDOW_START
            activityside(person, order.side).carried_orders += 1
            tape.order_keys[home][order.trader] = (person.born, order.step, order.rank)
        end
    end
    return tape
end

"""
    (tape::ParticipationTape)(home, market, orders, resets, t)

Observe social decisions before cash and share checks or dealer settlement.

### Arguments
Use the home population, new intentions, unconsumed post-fill choices and current second.
### Returns
Records interior-to-end moves and ready decisions by the trader who made them.
### Example
Pass the tape as the router's `observe_decisions` callback.
### Throws
An endpoint decision with an unexpected origin fails its assertion.
"""
function (tape::ParticipationTape)(home, market, orders, resets, t)

    # The previous published color is the prior rung for these social traders.
    endpoint = div(market.number_of_colors - 1, 2)
    for seat in eachindex(orders)
        person = tape.current[home][seat]

        # A replacement from the preceding second gets a separate record before its first decision.
        if person.born != market.born[seat]
            @assert market.born[seat] == t-1
            person = ResidentActivity(home, seat, market.born[seat], SideActivity(), SideActivity())
            tape.current[home][seat] = person
            push!(tape.people, person)
        end
        tape.following_fill[home][seat] = resets[seat] != 0

        # Waiting with a live limit order does not constitute a fresh decision to submit.
        if orders[seat] != 0 && !market.waiting[seat]
            side = activityside(person, orders[seat])
            crossed = abs(market.lastcolors[seat]) < endpoint
            @assert crossed != tape.following_fill[home][seat]
            side.crossings += crossed
            side.decisions += 1
        end
    end
    return nothing
end

"""
    (tape::ParticipationTape)(state, t, event; max_news_probability)

Advance the ordinary simulator and attribute its submissions and fills to the deciding resident.

### Arguments
Use the same state, news event and attention probability as the archived replay.
### Returns
The original routing result. Each recorded fill counts one completed order.
### Example
Pass the tape as the `advance!` argument of `weightedsegment!`.
### Throws
Mismatched order identities or submission counts fail the reconciliation checks.
"""
function (tape::ParticipationTape)(state, t, event; max_news_probability)

    # Retain only this second's new submissions in the two router buffers.
    minute = cld(t - WINDOW_START, 60) # disjoint trading minutes starting directly after the report
    for buffer in tape.submitted
        empty!(buffer)
    end
    step = size_step!(state, t, event; submissions=tape.submitted, max_news_probability, observe_decisions=tape)
    @assert sum(length, tape.submitted) == step.submitted_buys + step.submitted_sells

    # Record new orders before assigning fills so a same-second fill cannot count as a previous trade.
    for (home, buffer) in pairs(tape.submitted), order in buffer
        person = tape.current[home][order.trader]
        side = activityside(person, order.side)
        previous_minute = max(person.buy.latest_order_minute, person.sell.latest_order_minute)
        side.first_order_of_person_minute += Int(previous_minute < minute)
        side.active_minutes += Int(side.latest_order_minute < minute)
        side.latest_order_minute = minute
        side.submissions += 1
        side.following_fill += tape.following_fill[home][order.trader]
        prior_fills = person.sell.fills_a + person.sell.fills_b + person.buy.fills_a + person.buy.fills_b
        side.after_previous_fill_in_window += Int(prior_fills > 0)
        tape.order_keys[home][order.trader] = (person.born, order.step, order.rank)
        tape.queued_after_fill[home][order.trader] = tape.following_fill[home][order.trader]
    end

    # Match each fill to its submission before a replacement takes over the same seat.
    for trade in step.fills
        person = tape.current[trade.home][trade.trader]
        @assert tape.order_keys[trade.home][trade.trader] == (person.born, trade.submitted, trade.rank)
        side = activityside(person, trade.side)
        side.fills_a += Int(trade.venue == 1)
        side.fills_b += Int(trade.venue == 2)
        side.postfill_fills += tape.queued_after_fill[trade.home][trade.trader]
        side.carried_fills += Int(trade.submitted <= WINDOW_START)
        tape.order_keys[trade.home][trade.trader] = (-1,-1,-1)

        # Count only destinations drawn for the same resident after the dealer settles the order.
        if state.pilot.markets[trade.home].born[trade.trader] < t
            direction = sign(state.pilot.resets[trade.home][trade.trader])
            tape.destinations[2 + direction] += 1 # reverse, neutral, stay
        end
    end
    return step
end

"""
    participationsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

Trace the first two hours after the release and save counts for each resident and side.

### Arguments
The interval starts at the common fork. The optional sampler changes only the sources of visible colors.
### Returns
The original minute records for the traced interval.
### Example
Use this function as the recovery segment of the matched observer experiment.
### Throws
A queue identity, price, volume or recorded news response that differs from the archive fails validation.
"""
function participationsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

    # Stop all four matched branches at the previously studied two-hour endpoint.
    start = first(seconds)
    stop = start + 60 * WINDOW_MINUTES - 1 # last included second
    @assert start == NEWS_HOUR + 1 && stop <= last(seconds) && isnothing(state.submission_clock)
    tape = ParticipationTape(state.pilot.markets)
    path = weightedsegment!(state, event, seed, graph, arm, start:stop, last_trade, prior_close;
        sampler, advance! = tape)

    # Credit each order still waiting at the end to its original owner.
    for (home, market) in pairs(state.pilot.markets), queue in (market.buyqueue, market.sellqueue), order in queue.items
        person = tape.current[home][order.trader]
        @assert person.born == market.born[order.trader]
        @assert tape.order_keys[home][order.trader] == (person.born, order.step, order.rank)
        activityside(person, order.side).still_open += 1
    end
    observers = "fixed"

    # Name the otherwise identical arm in which sources change each second.
    if sampler !== nothing
        observers = "sampled"
    end
    archive = dirname(PARTICIPATION_ROOT)

    # The independent replication has a separate archive of the same minute quantities.
    if seed >= 49000
        archive = joinpath(archive, "replication")
    end
    archive_file = joinpath(archive, "wait-1", "sessions-3", "neighbor-sampling", "$graph-$seed.csv.gz")
    original = CSV.read(archive_file, DataFrame)
    selected = original[(original.arm .== arm) .& (original.observers .== observers) .&
        (first(path.minute) .<= original.minute .<= last(path.minute)), names(path)]
    @assert path == selected
    @assert sum(p.buy.fills_a + p.buy.fills_b for p in tape.people) == sum(path.purchases)
    @assert sum(p.sell.fills_a + p.sell.fills_b for p in tape.people) == sum(path.sales)

    # A side with zero events still contributes its resident to the population at risk.
    rows = NamedTuple[]
    for person in tape.people, side in (-1, 1)
        counts = activityside(person, side)
        fields = NamedTuple{fieldnames(SideActivity)}(Tuple(getfield(counts, k) for k in fieldnames(SideActivity)))
        @assert counts.submissions <= counts.decisions && counts.carried_fills <= counts.carried_orders
        @assert counts.submissions + counts.carried_orders >= counts.fills_a + counts.fills_b + counts.still_open
        push!(rows, (; person.home, person.seat, born=person.born-DAY_TWO_CLOSE, side, fields...))
    end
    folder = joinpath(PARTICIPATION_ROOT, "residents")
    target = joinpath(folder, "$graph-$seed-$arm-$observers.csv.gz")
    CSV.write(target * ".tmp", DataFrame(rows); compress=true)
    mv(target * ".tmp", target; force=true)
    return path
end

# Replay both independent cohorts with a temporary directory for the already archived minute paths.
if abspath(PROGRAM_FILE) == @__FILE__
    mkpath(joinpath(PARTICIPATION_ROOT, "residents"))
    jobs = [(RECOVERY_GRAPHS[mod1(i,4)], offset+i) for offset in (48000,49000) for i in 1:40]

    # An explicit replay replaces completed records after a change to the recorded quantities.
    if !(isempty(ARGS) || ARGS == ["--replay"])
        throw(ArgumentError("use --replay to replace previously recorded counts"))
    end

    # Rebuild a complete quartet when any one of the four validated resident files is missing.
    pending = Tuple{String,Int}[]
    for (graph, seed) in jobs
        names = ["$graph-$seed-$arm-$obs.csv.gz" for arm in ("background","background_earnings") for obs in ("fixed","sampled")]

        # Every file is installed only after its original market path passes the archive checks.
        if ARGS == ["--replay"] || !all(isfile.(joinpath.(PARTICIPATION_ROOT, "residents", names)))
            push!(pending, (graph,seed))
        end
    end
    weightedearnings(; background_check=true, markets=pending, cadence_output=mktempdir(),
        observer_factory=colorsources, recovery_segment! = participationsegment!)
end
