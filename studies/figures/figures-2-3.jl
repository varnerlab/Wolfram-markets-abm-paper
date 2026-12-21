# Run from the repository root with julia --project=studies -t 8 studies/figures/figures-2-3.jl
include(joinpath(@__DIR__, "..", "Include.jl"))

const FIGURE_RAW = joinpath(@__DIR__, "..", "pilots", "output", "figures-2-3-v1")
const FIGURE_GRAPHS = ("grid", "random", "smallworld", "preferential")
const FIGURE_SEEDS = (11, 29)
const FIGURE_LEANS = (-0.5, -0.25, 0.0, 0.25, 0.5)
const FIGURE_WARM = 200
const FIGURE_PULSE_END = 600
const FIGURE_END = 1600

"""
    repeatend(market, seat) -> Int

Starting at neutral, follow the trader's rules with a neutral neighborhood reading and no news until
an end or a previously visited middle color is reached. Returns the side that the trader repeatedly
reaches after resets to neutral. This is a property of the rules.

### Arguments
- `market`, `seat`: the market and seat whose current policy is classified.

### Returns
- `Int`: 1 for Buy, -1 for Sell, or 0 when neither end is reached.

### Example
`repeatend(market, 1)`

### Throws
Invalid rule numbers raise the errors of `rulesignal`.
"""
function repeatend(market, seat)::Int
    # A deterministic path through all middle colors must reach an end or repeat a color.
    K = div(market.number_of_colors - 1, 2)
    color = 0
    for move in 1:(2 * K - 1)
        signal = rulesignal(market.rules[seat, color + K], 0, market.number_of_bins, market.maxstep)
        color = clamp(color + signal, -K, K)
        if abs(color) == K
            return sign(color)
        end
    end
    return 0
end

"""
    expiring(queue, cutoff) -> Int

Count orders placed on or before the cutoff at the front of an arrival-ordered queue. Inspect the
expired orders on a copy of the queue.

### Arguments
- `queue`, `cutoff`: an order queue and the latest submission step due to expire.

### Returns
- `Int`: orders due to expire in the coming step, in these runs without a forced panic.

### Example
`expiring(market.sellqueue, step - market.patience)`

### Throws
None for a valid queue.
"""
function expiring(queue, cutoff)::Int
    # Most steps have no order old enough to expire.
    if isempty(queue) || peek(queue).step > cutoff
        return 0
    end
    saved = deepcopy(queue)
    number = 0
    while !isempty(saved) && peek(saved).step <= cutoff
        popfirst!(saved)
        number += 1
    end
    return number
end

"""
    nonzeroreadings(market) -> Int

Replay the coming step's attention draws on a copy of the attention stream. Count social traders whose
actual reading of visible colors falls outside the middle bin. The market consumes its own draws in step!.

### Arguments
- `market`: a market configured to read visible colors.

### Returns
- `Int`: the number of nonzero readings in the coming step.

### Example
`nonzeroreadings(market)`

### Throws
An assertion fails if the market reads intentions.
"""
function nonzeroreadings(market)::Int
    @assert market.reading isa ReadColors
    rng = copy(market.attentionrng)
    K = div(market.number_of_colors - 1, 2)
    B = div(market.number_of_bins - 1, 2)
    number = 0
    # Every seat consumes one attention draw per followed trader in the same order as step!.
    for seat in eachindex(market.colors)
        followed = market.graph.followed[seat]
        weights = market.graph.attention[seat]
        total = 0
        for k in eachindex(followed)
            if rand(rng) < weights[k]
                total += market.lastcolors[followed[k]]
            end
        end
        if !market.pricesensitive[seat] && neighborhoodbin(total, K * length(followed), B, market.rounding) != 0
            number += 1
        end
    end
    return number
end

"""
    figuretwo(settings, folder) -> Nothing

Run uniform entry and retain the orders, colors, policy class of each leaver, age at exit and final
occupants. Each step counts the two sides separately. Attention readings are sampled every 20 steps.

### Arguments
- `settings`, `folder`: study settings and an empty output directory for this market.

### Returns
- `nothing`. Writes the step record, leavers and final occupants as CSV files.

### Example
`figuretwo(settings, folder)`

### Throws
An assertion fails if the order counts, policy records or exit log disagree.
"""
function figuretwo(settings, folder)::Nothing
    market = buildmarket(settings)
    N = length(market.colors)
    log = SocialGraphMarkets._leaverlog()
    classes = zeros(Int, N)
    for seat in eachindex(classes)
        classes[seat] = repeatend(market, seat)
    end
    leftclass = Int[]
    colors = zeros(Int, settings.colors)
    rows = NamedTuple[]
    for t in 1:FIGURE_END
        # Count expiring orders before matching and read the upcoming social inputs without moving the stream.
        expired_buy = expiring(market.buyqueue, t - settings.patience)
        expired_sell = expiring(market.sellqueue, t - settings.patience)
        nonzero = missing
        if mod(t - 1, 20) == 0
            nonzero = nonzeroreadings(market)
        end
        previous = length(log.step)
        step = step!(market, t; leaverlog = log, colorcount = colors)
        @assert previous + step.left == length(log.step)
        @assert expired_buy + expired_sell <= step.canceled
        @assert sum(colors) == N
        @assert step.buyqueue + step.sellqueue <= N
        # Link every leaver to its old policy before reading the rules of the replacement in the same seat.
        for k in (previous + 1):length(log.step)
            seat = log.seat[k]
            push!(leftclass, classes[seat])
            classes[seat] = repeatend(market, seat)
        end
        # Dealer net sales and total fills identify the number of dealer fills on each side.
        @assert iseven(step.filled + step.dealer)
        filled_buy = step.matched + div(step.filled + step.dealer, 2)
        filled_sell = step.matched + div(step.filled - step.dealer, 2)
        push!(rows, (step = t, price = step.price, buyintent = last(colors), sellintent = first(colors),
            nonzero = nonzero, buys = step.buys, sells = step.sells, filled_buy, filled_sell,
            expired_buy, expired_sell, waiting_buy = step.buyqueue, waiting_sell = step.sellqueue,
            canceled = step.canceled, rejected = step.rejected, left = step.left))
    end
    # Keep every exit, and the denominator for the comparison of leavers with seated traders.
    departures = DataFrame(log; copycols = false)
    departures.repeat_end = leftclass
    CSV.write(joinpath(folder, "leavers.csv"), departures)
    occupants = DataFrame(seat = collect(1:N), age = FIGURE_END .- market.born, repeat_end = classes)
    CSV.write(joinpath(folder, "occupants.csv"), occupants)
    CSV.write(joinpath(folder, "steps.csv"), DataFrame(rows))
    return nothing
end

"""
    pricephase!(market, laststep, entrants) -> DataFrame

Advance an existing market to an absolute step. Record prices and the neutral-reading policy classes
of actual incoming traders, counting each entrant once at replacement.

### Arguments
- `market`, `laststep`, `entrants`: market, last step, and whether this phase measures entrants.

### Returns
- A data frame with step, price, and entry counts.

### Example
`pricephase!(market, 200, false)`

### Throws
An assertion fails if the per-seat entry counts disagree with the number of departures.
"""
function pricephase!(market, laststep, entrants)::DataFrame
    rows = NamedTuple[]
    for t in (market.steps + 1):laststep
        step = step!(market, t)
        counts = zeros(Int, 3)
        if entrants && step.left > 0
            # Entry occurs after the step's trades and writes this step to the seat's birth date.
            for seat in eachindex(market.born)
                if market.born[seat] == t
                    counts[repeatend(market, seat) + 2] += 1
                end
            end
            @assert sum(counts) == step.left
        end
        push!(rows, (step = t, price = step.price, left = step.left, entry_classes_recorded = entrants,
            repeat_sell = counts[1], neither = counts[2], repeat_buy = counts[3]))
    end
    return DataFrame(rows)
end

"""
    figurethree(settings, folder, cash, holdings) -> Nothing

Fork matched markets at the change in the entry mix and at the end of the temporary change. The
uniform control, permanent shifts, and temporary shifts share the same market through their common phases.
Only entrants from step 201 onward receive the specified cash and shares.

### Arguments
- `settings`, `folder`: initial market settings and an empty output directory.
- `cash`, `holdings`: cash and shares brought by entrants after the common starting phase.

### Returns
- `nothing`. Each CSV stores one shared or branched phase of the price trajectory.

### Example
`figurethree(settings, folder, 1000.0, 10)`

### Throws
Market construction and stepping propagate errors from the package.
"""
function figurethree(settings, folder, cash, holdings)::Nothing
    # All arms share the initial holdings, dealer, rules, market history and random streams.
    start = buildmarket(settings)
    CSV.write(joinpath(folder, "start.csv"), pricephase!(start, FIGURE_WARM, false))
    setstartingbudget!(start, cash, holdings)
    for lean in FIGURE_LEANS
        market = deepcopy(start)
        setentrymix!(market, buildentrymix(merge(settings, (lean = lean,))))
        prefix = joinpath(folder, string("lean_", lean))
        CSV.write(prefix * "_shift.csv", pricephase!(market, FIGURE_PULSE_END, true))
        # At the fork all holdings, policies and waiting orders are identical in the two arms.
        if lean != 0.0
            temporary = deepcopy(market)
            setentrymix!(temporary, buildentrymix(settings))
            CSV.write(prefix * "_temporary.csv", pricephase!(temporary, FIGURE_END, false))
        end
        CSV.write(prefix * "_permanent.csv", pricephase!(market, FIGURE_END, false))
    end
    return nothing
end

"""
    runfigures() -> Nothing

Run each graph and replicate for Figures 2 and 3. Complete cases carry their settings and a completion
marker. Interrupted cases are rerun. An optional argument of 2 or 3 selects one figure.

### Arguments
- None. The command line can select the figure.

### Returns
- `nothing`. Raw files are placed in the figures-2-3-v1 pilot output directory.

### Example
`julia --project=studies -t 8 studies/figures/figures-2-3.jl 2`

### Throws
Invalid figure numbers and failed run checks raise errors.
"""
function runfigures()::Nothing
    checkthreads()
    selected = [2, 3]
    if !isempty(ARGS)
        selected = [parse(Int, only(ARGS))]
        @assert only(selected) in (2, 3)
    end
    jobs = NamedTuple[]
    for graph in FIGURE_GRAPHS, seed in FIGURE_SEEDS
        settings = merge(baselinesettings(), (side = 256, bins = 5, reading = "color", rounding = "away",
            fill = "limit", tolerance = 0.002, patience = 5, maxstep = 1, pricesensitive = 0.0,
            kind = graph, seed = seed, graphseed = seed))
        if 2 in selected
            for exit in ("closed", "turnover", "empty")
                push!(jobs, (figure = 2, settings = merge(settings, (exit = exit,)), cash = 1000.0, shares = 10))
            end
        end
        if 3 in selected
            for (cash, shares) in ((1000.0, 10), (750.0, 15))
                push!(jobs, (figure = 3, settings = settings, cash = cash, shares = shares))
            end
        end
    end
    commit = codecommit()
    # Each job owns its market, streams, and output files. Mark completion only after saving all data.
    Threads.@threads :dynamic for job in jobs
        settings = job.settings
        folder = joinpath(FIGURE_RAW, string("figure", job.figure), settings.kind, string(settings.seed),
            string(settings.exit, "-", Int(job.cash), "-", job.shares))
        marker = joinpath(folder, "done")
        if !isfile(marker)
            mkpath(folder)
            metadata = Dict("settings" => tabledict(settings), "commit" => commit, "julia" => string(VERSION),
                "warmup_end" => FIGURE_WARM, "pulse_end" => FIGURE_PULSE_END, "last_step" => FIGURE_END,
                "entrant_cash" => job.cash, "entrant_shares" => job.shares, "entry_leans" => collect(FIGURE_LEANS))
            openfile = open(joinpath(folder, "settings.toml"), "w")
            TOML.print(openfile, metadata)
            close(openfile)
            if job.figure == 2
                figuretwo(settings, folder)
            else
                figurethree(settings, folder, job.cash, job.shares)
            end
            touch(marker)
            println("Completed ", relpath(folder, FIGURE_RAW))
            flush(stdout)
        end
    end
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    runfigures()
end
