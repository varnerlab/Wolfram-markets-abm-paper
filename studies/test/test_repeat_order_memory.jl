# Isolate the figure drivers from the main study test namespace.
module RepeatOrderMemoryTests

using Test
include(joinpath(@__DIR__, "..", "figures", "repeat-order-memory.jl"))

# Force Alice to have just sold. Check both destinations and both sides of the minute-15 cutoff.
@testset "Timing and visible color across the interruption boundary" begin

    # Create a closed market with no external signal. Other residents hold their current rung.
    settings = merge(baselinesettings(), (; side=4, kind="grid", reading="color", fill="limit",
        news=0.0, pricesensitive=0.0, exit="closed", limit_per_trader=1.0))
    for side in (-1, 1), start in (MEMORY_CUTOFF-1, MEMORY_CUTOFF, MEMORY_CUTOFF+1)

        # Set the previous sale and the 50/50 draw explicitly so both outcomes are deterministic.
        a = buildmarket(settings)
        b = buildmarket(merge(settings, (; seed=2)))
        pilot = TwoExchangePilot(a, b)
        a.rules .= rulenumber(zeros(Int, 9), 1)
        b.rules .= rulenumber(zeros(Int, 9), 1)
        a.steps = b.steps = start
        a.colors[1] = a.lastcolors[1] = -2
        pilot.resets[1][1] = -side * 2
        seats = (repeatseats(a, pilot.resets[1]), repeatseats(b, pilot.resets[2]))
        clock = RepeatClock(MEMORY_CUTOFF, seats, RepeatMinute())
        seats[1].last_fill[1] = start
        delay = 1

        # A fill at the cutoff itself must still wait five full seconds.
        if start <= MEMORY_CUTOFF
            delay = 5
        end

        # No order can acquire a limit, a queue position, or a cancellation timer before eligibility.
        for j in 1:(delay-1)
            step = routingstep!(pilot, start+j; submission_clock=clock)
            @test isempty(step.fills) && !a.waiting[1]
            @test a.lastcolors[1] == 2 * side && a.lastorders[1] == 0
            @test isempty(a.buyqueue) && isempty(a.sellqueue)

            # A replacement cannot inherit Alice's visibly held decision.
            if j == 1
                replacement, held = deepcopy((pilot, clock))
                SocialGraphMarkets._enter!(replacement.markets[1], 1, start+j)
                replacement.markets[1].rules[1,:] .= rulenumber(zeros(Int, 9), 1)
                step = routingstep!(replacement, start+j+1; submission_clock=held)
                @test isempty(step.fills) && held.seats[1].held_side[1] == 0
                @test replacement.markets[1].lastcolors[1] == 0
            end
        end

        # The order is born at the correct second and can wait on the books for dealer capacity.
        a.dealer.limit = b.dealer.limit = 0
        submissions = MyOrderModel[]
        routingstep!(pilot, start+delay; submission_clock=clock, a_submissions=submissions)
        order = only(submissions)
        @test order.step == start+delay && order.side == side && a.waiting[1]
        @test clock.minute.held_seconds == delay-1

        # An order already on the book keeps its original rank until a dealer fills it.
        a.dealer.limit = b.dealer.limit = 1
        trade = only(routingstep!(pilot, start+delay+1; submission_clock=clock).fills)
        @test trade.submitted == order.step && trade.rank == order.rank
    end
end

end
