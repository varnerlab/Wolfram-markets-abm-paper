# Verify the original clock without copying a market at either policy boundary.
include(joinpath(@__DIR__, "continuous-news.jl"))
using Test

# The independent replay reads the score directly from the absolute clock on all trading days.
struct UninterruptedNews
    second::NewsReaders
    mixes::Dict{Float64,MyEntryMixModel}
    eligible::Vector{Int}
    observed::Vector{Int}
    expected::Vector{Float64}
end

"""
    (feed::UninterruptedNews)(pilot, reader, t, moves)

Use one uninterrupted score series to update both exchanges and their entry policies.

### Arguments
Supply the active pilot, first reader, absolute second and first population's moves.

### Returns
The two vectors of moves. This check bypasses the scheduled entry and day-three copying code.

### Example
Use the feed as the callback of `size_step!` with a maximum probability of 1/60.

### Throws
The two public scores must match at every second.
"""
function (feed::UninterruptedNews)(pilot, reader, t, moves)

    # Neither the policy distribution nor the response intensity changes at a day boundary.
    score = reader.scores[t]
    @assert feed.second.scores[t] == score

    # Set the actual entry distribution from the current score on each exchange.
    for market in pilot.markets
        setentrymix!(market, feed.mixes[score])
    end
    other = feed.second(pilot.markets[2], t; max_probability=1/60)

    # Independently recount initial exposure using only the colors and pending orders before settlement.
    if t <= DAY_TWO_CLOSE
        directions = (moves, other)

        # All traders here use local colors. Waiting orders and endpoint decisions take precedence.
        for (venue, market) in pairs(pilot.markets)
            @assert !any(market.pricesensitive) && iszero(market.news)
            bound = (market.number_of_colors - 1) ÷ 2 # magnitude of the Buy and Sell endpoints
            n = 0

            # A direct response replaces a policy move only for a free seat inside the ladder.
            for i in eachindex(market.colors)

                # Count a news decision even if the policy alone would have made the same move.
                if !market.waiting[i] && -bound < market.colors[i] < bound
                    n += 1
                    feed.observed[venue] += !iszero(directions[venue][i])
                end
            end
            feed.eligible[venue] += n
            feed.expected[venue] += n * abs(score) / 60
        end
    end
    return (moves, other)
end

"""
    checkcontinuity(inputs, graph, seed)

Compare uninterrupted trading with both parts of a copied market. Check rapid repeats by
marking each order at submission, independently of the last-fill times in the copied markets.

### Arguments
Supply the common experiment inputs, network and one of the four verification seeds.

### Returns
The number of matched minute closes, each with separate purchase and sale checks.

### Example
Use `checkcontinuity(continuoussettings(), "grid", 48001)` after the replay run.

### Throws
A difference in holdings, price, fills, repeat counts or exposure fails the test.
"""
function checkcontinuity(inputs, graph, seed)

    # Use the same initial endowments and independent local random streams.
    state = size_pair(seed, last(SIZE_CASES), merge(inputs.settings, (; kind=graph)),
        MyEntryMixModel[], inputs.width; initial_state_only=true)
    a, b = state.pilot.markets
    reader = newsreaders(20_000+seed, :bursts, :variable; seats=length(b.born))
    reader.scores .= state.readers.scores
    reader.entrant_chance .= state.readers.entrant_chance
    feed = UninterruptedNews(reader, inputs.mixes, zeros(Int, 2), zeros(Int, 2), zeros(2))
    @test iszero(a.news) && iszero(b.news)
    @test a.entrymix.lean == b.entrymix.lean
    @test reader.entry_rng != state.readers.entry_rng && reader.attention_rng != state.readers.attention_rng

    # Compare to the saved branch that never changed either neighbors or the post-fill policy.
    folder = joinpath(CONTINUOUS_ROOT, "replay", "wait-1")
    table = CSV.read(joinpath(folder, "$graph-$seed.csv.gz"), DataFrame)
    keep = (table.arm .== "background") .& (table.policy .== "reference") .& (table.observers .== "fixed")
    expected = sort(table[keep, :], :minute)
    counts = only(eachrow(CSV.read(joinpath(folder, "exposure", "$graph-$seed.csv"), DataFrame)))
    @test expected.minute == collect(1:180)
    @test counts.actions_a > 0 && counts.actions_b > 0 && counts.seconds == DAY_TWO_CLOSE
    last_trade = dealerquotes(state.pilot).reference
    purchases = sales = 0

    # A seat can have only one live order. Keep its flag until the next submission.
    submissions = (MyOrderModel[], MyOrderModel[])
    previous = (falses(length(a.born)), falses(length(b.born)))
    rapid = (copy(previous[1]), copy(previous[2]))
    repeated = carried = 0

    # Carry both readers and the broker through the scheduled opening and report end without interruption.
    for t in 1:(DAY_TWO_CLOSE + 180*60)

        # The reference policy gives every continuing investor a nonzero choice after a fill.
        for h in 1:2
            empty!(submissions[h])
            previous[h] .= state.pilot.resets[h] .!= 0 # only fills in the preceding second
        end
        step = size_step!(state, t, feed; submissions, max_news_probability=1/60)
        @assert a.entrymix === b.entrymix === inputs.mixes[state.readers.scores[t]]

        # Record the decision when the order enters the queue, including orders filled immediately.
        for h in 1:2, order in submissions[h]
            rapid[h][order.trader] = previous[h][order.trader]
        end

        # Compare execution and submission on the same absolute clock on either side of each copy.
        boundary = t <= DAY_TWO_CLOSE + NEWS_HOUR ? DAY_TWO_CLOSE : DAY_TWO_CLOSE + NEWS_HOUR
        for trade in step.fills
            last_trade = trade.price
            purchases += Int(trade.side > 0)
            sales += Int(trade.side < 0)
            flagged = rapid[trade.home][trade.trader]
            repeated += Int(flagged)
            carried += Int(flagged && trade.submitted <= boundary)
        end

        # The prior close, the two resident populations and the first news scores are shared.
        if t == DAY_TWO_CLOSE
            @test last_trade == counts.last_trade == first(expected.prior_close)
            @test counts.contrarians_a == state.readers.residents
            @test counts.contrarians_b == reader.residents
            @test feed.eligible == [counts.eligible_a, counts.eligible_b]
            @test feed.observed == [counts.actions_a, counts.actions_b]
            @test isapprox(feed.expected, [counts.expected_a, counts.expected_b]; rtol=1e-12)
            purchases = sales = repeated = carried = 0
        elseif t > DAY_TWO_CLOSE && rem(t-DAY_TWO_CLOSE, 60) == 0

            # An order placed before the copy contributes to volume when it fills.
            m = div(t-DAY_TWO_CLOSE, 60) # completed minute after the common close
            @test last_trade == expected.price[m]
            @test (purchases, sales) == (expected.purchases[m], expected.sales[m])
            @test timingshares(state) == (expected.end_a[m], expected.end_b[m])
            @test repeated == expected.repeated_fills[m]
            @test carried == expected.inherited_repeated_fills[m]
            purchases = sales = repeated = carried = 0
        end
    end
    return nrow(expected)
end

# Install the completion record only after all four networks pass.
if abspath(PROGRAM_FILE) == @__FILE__
    inputs = continuoussettings()
    @testset "Continuous ordinary news across both copying times" begin

        # These seeds belong to the verification sample, outside the primary comparisons.
        for (i, graph) in pairs(RECOVERY_GRAPHS)
            @test checkcontinuity(inputs, graph, 48000+i) == 180
        end
    end
    write(joinpath(CONTINUOUS_ROOT, "replay-verified.txt"),
        "Uninterrupted trading matched all 720 ordinary minute closes, purchases, sales, dealer inventories, rapid repeats and repeats already queued at each copy.\n")
end
