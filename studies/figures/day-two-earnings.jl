# Run from the repository root with julia --project=studies -t 8 studies/figures/day-two-earnings.jl
include(joinpath(@__DIR__, "refine-dealer-liquidity.jl"))

# The report arrives between sessions. The next simulated second is the day 3 open.
const DAY_TWO_CLOSE = FACTS_PREFIX + 2 * FACTS_MINUTES * 60
const REPORT_DURATION = 300
const ATTENTION_HALF_LIFE = 60
const EARNINGS_DIR = joinpath(@__DIR__, "results", "day-two-earnings")

# Run one version of the same market and record the opening transaction and the nearby trade prices.
function earningsrun(seed, announced, depth, width)

    # Assign B's residents a persistent interpretation using the same entry rule as A on an independent stream.
    readers_b = newsreaders(20_000 + seed, :off, :variable; seats=ROUTING_SIDE^2)
    attention = Xoshiro(120_000 + seed)
    eligible = zeros(Int, 2)
    contrarian = zeros(Int, 2)
    tape = NamedTuple[]
    opening = Ref(NaN)
    opening_second = Ref(0)
    arm = announced ? "report" : "usual"

    # Compose the ordinary feed and the public announcement before any orders arrive.
    function report_moves!(pilot, readers_a, t, ordinary)

        # Track B's entrants from initialization until the last possible report response.
        second = t - DAY_TWO_CLOSE
        if second > REPORT_DURATION
            return (ordinary, nothing)
        end

        # Before the announcement, the second population only accumulates a history of resident types.
        readers_b(pilot.markets[2], t)
        if second <= 0
            return (ordinary, nothing)
        end

        # Count the traders who can take a headline-driven ladder step at the opening decision.
        readers = (readers_a, readers_b)
        if second == 1

            # Compute both exchanges' counts from the state immediately before they react.
            for (home, market) in pairs(pilot.markets)

                # Only social traders on an interior rung with no waiting order use the report here.
                endpoint = div(market.number_of_colors - 1, 2)
                available = .!market.pricesensitive .& .!market.waiting .& (abs.(market.colors) .< endpoint)
                eligible[home] = count(available)
                contrarian[home] = count(available .& readers[home].contrarians)
            end
        end

        # In the control, both groups keep their ordinary inputs after the open as well.
        if !announced
            return (ordinary, nothing)
        end

        # An attending trader follows this report for the second. Everyone else keeps their usual input.
        chance = exp2(-(second - 1) / ATTENTION_HALF_LIFE) # full attention on the first second
        responses = (copy(ordinary), readers_b.moves) # B's usual news moves are all zero
        for (home, moves) in pairs(responses)

            # Draw each seated trader's attention independently at the current announcement strength.
            for i in eachindex(moves)

                # A contrarian reads the bad report as a reason to move one rung toward buying.
                if rand(attention) < chance
                    moves[i] = readers[home].contrarians[i] ? 1 : -1
                end
            end
        end
        return responses
    end

    # Observe the final pre-report minute and fifteen minutes of transactions after the announcement.
    function observe_step!(step, t, last_trade)

        # Zero marks the last second of day 2. Positive times measure seconds of day 3 trading.
        second = t - DAY_TWO_CLOSE
        if -60 <= second <= 900

            # Save the first actual execution separately from the last execution within its second.
            if second > 0 && opening_second[] == 0 && !isempty(step.fills)
                opening[] = first(step.fills).price
                opening_second[] = second
            end

            # Count completed purchases and sales across both dealers in this second.
            buys = count(f -> f.side == 1, step.fills)
            sells = length(step.fills) - buys
            push!(tape, (; seed, arm, second, last_trade, buys, sells))
        end
    end

    # All executions use the existing automatic dealer router and the calibrated liquidity process.
    run = routingexperiment(seed, true, true; depth=depth * RESERVE_MULTIPLE, dealer_vol=DEALER_VOL,
        prepare_dealers! = postingrule(seed, width, "common"), replay_news=false, report_moves!, observe_step!)
    @assert opening_second[] > 0 && all(run.minutes.no_fill_seconds .< 60)
    minutes = select(run.minutes, :seed, :session, :minute, :last_trade, :shares_a, :shares_b,
        :net_aa, :net_ab, :net_ba, :net_bb)
    minutes.arm .= arm
    market_open = (; seed, arm, opening_price=opening[], opening_second=opening_second[],
        eligible_a=eligible[1], eligible_b=eligible[2], contrarian_a=contrarian[1], contrarian_b=contrarian[2])
    return (; minutes, tape=DataFrame(tape), market_open)
end

# Reproduce each saved baseline and check that the intervention begins from exactly the same market.
function daytwoearnings()

    # Read the chosen calibration, the original confirmation runs and their full price and inventory records.
    ranking = first(CSV.read(joinpath(REFINE_DIR, "ranking.csv"), DataFrame))
    archived = CSV.read(joinpath(REFINE_DIR, "confirmation-minutes.csv"), DataFrame)
    calibrated = subset(archived, :depth => ByRow(==(ranking.depth)), :width => ByRow(==(ranking.width)),
        :coupling => ByRow(==("common")))
    pairs_by_seed = Vector{NamedTuple}(undef, length(REFINE_SEEDS))
    Threads.@threads :dynamic for i in eachindex(pairs_by_seed)

        # Run the identical priority, dealer noise, liquidity, and ordinary news rules in both markets.
        seed = REFINE_SEEDS[i]
        usual = earningsrun(seed, false, ranking.depth, ranking.width)
        report = earningsrun(seed, true, ranking.depth, ranking.width)
        baseline = sort(calibrated[calibrated.seed .== seed, :], [:session, :minute])
        columns = [:session, :minute, :last_trade, :shares_a, :shares_b, :net_aa, :net_ab, :net_ba, :net_bb]
        @assert usual.minutes[:, columns] == baseline[:, columns]
        before = 1:(2 * FACTS_MINUTES)
        @assert usual.minutes[before, columns] == report.minutes[before, columns]
        @assert usual.tape[usual.tape.second .<= 0, [:second, :buys, :sells, :last_trade]] ==
            report.tape[report.tape.second .<= 0, [:second, :buys, :sells, :last_trade]]
        @assert all(k -> usual.market_open[k] == report.market_open[k],
            (:eligible_a, :eligible_b, :contrarian_a, :contrarian_b))
        pairs_by_seed[i] = (; usual, report)
        println("Verified both paths for seed ", seed)
        flush(stdout)
    end

    # Save both arms in seed order so figure and event statistics can be regenerated without simulation.
    mkpath(EARNINGS_DIR)
    runs = [arm for pair in pairs_by_seed for arm in (pair.usual, pair.report)]
    CSV.write(joinpath(EARNINGS_DIR, "minutes.csv"), reduce(vcat, [arm.minutes for arm in runs]))
    CSV.write(joinpath(EARNINGS_DIR, "event-seconds.csv"), reduce(vcat, [arm.tape for arm in runs]))
    CSV.write(joinpath(EARNINGS_DIR, "opening-trades.csv"), DataFrame([arm.market_open for arm in runs]))
end

# Launch the paired runs only when this file is the entry point.
if abspath(PROGRAM_FILE) == @__FILE__
    daytwoearnings()
end
