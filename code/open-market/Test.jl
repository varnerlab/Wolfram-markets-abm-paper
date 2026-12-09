# Test.jl — checks of the open market.
#   julia --project=code --startup-file=no code/open-market/Test.jl
include("Include.jl");
using Test

# The archived inventory-visibility study, with the hashes of its closed-market runs -
const ARCHIVE = joinpath(@__DIR__, "..", "..", "output", "rebuilt", "inventory-visibility-v1", "Run-Summary.csv");

"""
    plain_run(config; pre, boundary, switched) -> MyModelBSimulationResult

Run one market with no observer, as the manuscript's studies do.
"""
function plain_run(config::MyModelBConfiguration; pre::Int64, boundary::Symbol, switched::Bool)
    activation_step = config.steps + 1;
    if switched == true
        activation_step = pre + 1;
    end
    return simulate(config; clearing = :reserve, minority_population = :interior, boundary_mode = boundary,
        rule_activation_step = activation_step, snapshot_steps = [pre], verbose = false);
end

"""
    same_run(a, b) -> Bool

Say whether two simulation results have identical prices, intentions, cash,
filled orders, and saved grids.
"""
function same_run(a::MyModelBSimulationResult, b::MyModelBSimulationResult)::Bool
    if a.prices != b.prices || a.sell_fraction != b.sell_fraction || a.buy_fraction != b.buy_fraction
        return false;
    end
    if a.total_cash != b.total_cash || a.executed_buys != b.executed_buys || a.executed_sells != b.executed_sells
        return false;
    end
    return a.frames == b.frames;
end

"""
    closed_step_indices(history) -> Vector{Int64}

The steps at which the exchange was closed, from history column 11.
"""
function closed_step_indices(history::Matrix{Float64})::Vector{Int64}
    closed = Int64[];
    for t in 1:size(history, 1)
        if history[t, 11] == 0.0
            push!(closed, t);
        end
    end
    return closed;
end

@testset "Every mechanism off reproduces the run with no observer" begin
    for boundary in (:hold, :endogenous)
        for h in (1.0, 100.0)
            for switched in (true, false)
                config = build_open_market_configuration(L = 12, pre = 40, post = 100, seed = 45, h = h);
                base = plain_run(config; pre = 40, boundary = boundary, switched = switched);
                run = checked_open_run(config, (;); pre = 40, boundary = boundary, switched = switched);
                history = run.observer.history;
                @test same_run(base, run.result)
                @test all(iszero, history[:, 1:5])
                @test all(iszero, history[:, 8:10])
                @test all(isone, history[:, 11])
            end
        end
    end
end

@testset "Closed runs reproduce the archived manuscript histories" begin
    archive = CSV.read(ARCHIVE, DataFrame);
    checked = 0;
    for boundary in (:hold, :endogenous)
        for seed in 730001:730003
            for (role, f) in (("switch", 0.2), ("control", 0.25))

                # The archived row of this run -
                rows = archive[(archive.mode .== "original") .& (archive.role .== role) .&
                    (archive.seed .== seed) .& (archive.boundary .== String(boundary)) .&
                    (archive.h .== 100.0) .& (archive.f .== f) .& (archive.L .== 64) .&
                    (archive.post .== 3000), :];
                @test nrow(rows) == 1

                # The same run, with an open market that has every mechanism off -
                config = build_open_market_configuration(L = 64, pre = 1000, post = 3000, seed = seed, f = f, h = 100.0);
                run = checked_open_run(config, (;); pre = 1000, boundary = boundary, switched = (role == "switch"));
                @test array_digest(run.result.prices) == rows.price_history_sha256[1]
                @test array_digest(run.result.sell_fraction) == rows.sell_history_sha256[1]
                @test array_digest(run.result.frames[4000]) == rows.final_grid_sha256[1]
                checked += 1;
            end
        end
    end
    @test checked == 12
end

@testset "A new player brings starting resources and keeps the seat's intention" begin
    config = build_open_market_configuration(L = 8, pre = 2, post = 2);
    observer = build(MyOpenMarketObserver, (config = config, refresh_rate = 1.0, contrarian_fraction = 0.5));

    # Every interior trader starts with 3 USD and no shares -
    books = build_agent_books(config);
    books.cash[2:7, 2:7] .= 3.0;
    books.shares[2:7, 2:7] .= 0;
    edge_cash = books.cash[1, 3];
    grid = rand(Xoshiro(1), 0:2, 8, 8);
    saved = copy(grid);
    dealer = build_reserve_dealer(config, Int64(36));

    # With a refresh rate of one, every interior trader is replaced -
    market_before_step!(observer, 1, grid, books, 100.0, 100.0, 0.0, dealer);
    @test grid == saved
    @test all(==(1000.0), books.cash[2:7, 2:7])
    @test all(==(10), books.shares[2:7, 2:7])
    @test books.cash[1, 3] == edge_cash
    @test observer.history[1, 1] == 36
    @test observer.history[1, 2] == 36 * (1000.0 - 3.0)
    @test observer.history[1, 3] == 36 * 10
    @test observer.history[1, 6] == 1.0
    @test observer.history[1, 7] == 1.0
    @test 0 < count(observer.is_contrarian) < 36
    @test any(observer.is_contrarian[1, :]) == false
    @test any(observer.is_contrarian[:, 8]) == false
end

@testset "Contrarian and fresh players read their own lookup tables" begin
    config = build_open_market_configuration(L = 8, pre = 2, post = 3);
    world, agents, major = _build_ca_components(config; rng = Xoshiro(1), minority_population = :interior);
    grid = rand(Xoshiro(2), 0:2, 8, 8);
    expected = _ca_step(grid, world, agents, major);

    # Before the market opens, no trader is a contrarian yet -
    observer = build(MyOpenMarketObserver, (config = config, contrarian_fraction = 1.0, contrarian_rule = 377));
    @test market_ca_step(observer, 1, grid, world, agents, major) == expected

    # Every interior trader is a contrarian and reads the contrarian table -
    copyto!(observer.is_contrarian, observer.starting_contrarians);
    next = market_ca_step(observer, 1, grid, world, agents, major);
    table = open_rule_table(377);
    @test table == [2, 2, 2, 1, 1, 1, 0, 0, 0]
    for row in 2:7
        for col in 2:7
            neighbor_sum = grid[row, col-1] + grid[row, col+1] + grid[row-1, col] + grid[row+1, col];
            @test next[row, col] == table[neighbor_sum+1]
        end
    end
    @test next[1, :] == expected[1, :]
    @test next[:, 8] == expected[:, 8]

    # Fresh players follow Rule 0 (always Buy) from fresh_step on -
    observer = build(MyOpenMarketObserver, (config = config, fresh_fraction = 1.0, fresh_step = 3, fresh_rule = 0));
    @test market_ca_step(observer, 2, grid, world, agents, major) == expected
    @test all(==(0), market_ca_step(observer, 3, grid, world, agents, major)[2:7, 2:7])
end

@testset "Ledgers balance and paired histories match with every mechanism on" begin
    for boundary in (:hold, :endogenous)
        settings = (refresh_rate = 0.01, contrarian_fraction = 0.25, noise_volatility = 0.4,
            fresh_fraction = 0.25, fresh_step = 90);
        config = build_open_market_configuration(L = 16, pre = 60, post = 120, seed = 7);
        switch = checked_open_run(config, settings; pre = 60, boundary = boundary, switched = true);
        control = checked_open_run(config, settings; pre = 60, boundary = boundary, switched = false);
        @test switch.result.prices[1:62] == control.result.prices[1:62]
        @test switch.result.sell_fraction[1:61] == control.result.sell_fraction[1:61]

        # The same players leave and the dealer gets the same noise in both markets -
        @test switch.observer.history[:, [1, 4]] == control.observer.history[:, [1, 4]]
        @test switch.result.sell_fraction != control.result.sell_fraction
        @test sum(switch.observer.history[:, 1]) > round(0.25 * 14^2)
        @test any(!iszero, switch.observer.history[:, 4])
    end
end

@testset "Opening at the switch keeps the closed history before it" begin
    config = build_open_market_configuration(L = 16, pre = 60, post = 120, seed = 7);
    closed = checked_open_run(config, (;); pre = 60, boundary = :endogenous, switched = true);
    late = checked_open_run(config, (refresh_rate = 0.01, contrarian_fraction = 0.25, open_step = 61);
        pre = 60, boundary = :endogenous, switched = true);
    early = checked_open_run(config, (refresh_rate = 0.01, contrarian_fraction = 0.25);
        pre = 60, boundary = :endogenous, switched = true);
    @test late.result.prices[1:61] == closed.result.prices[1:61]
    @test late.result.sell_fraction[1:61] == closed.result.sell_fraction[1:61]
    @test all(iszero, late.observer.history[1:60, 1])
    @test late.result.sell_fraction != closed.result.sell_fraction
    @test early.result.sell_fraction[1:61] != closed.result.sell_fraction[1:61]
end

@testset "Entry mix: new players bring their own rules" begin
    rng = Xoshiro(3);
    table = zeros(Int64, 9);
    baseline_table = open_rule_table(19280);

    # A spread with no change returns the base rule; a certain change alters every response -
    draw_table!(table, build(MyEntryMix, (kind = :spread, rule = 19280, change = 0.0)), rng);
    @test table == baseline_table
    draw_table!(table, build(MyEntryMix, (kind = :spread, rule = 19280, change = 1.0)), rng);
    @test all(table .!= baseline_table)
    draw_table!(table, build(MyEntryMix, (kind = :uniform,)), rng);
    @test all(in(0:2), table)

    # A spread of 0.2 changes about 20% of the responses -
    mix = build(MyEntryMix, (kind = :spread, rule = 19280, change = 0.2));
    changed = 0;
    for draw in 1:20_000
        draw_table!(table, mix, rng);
        changed += count(table .!= baseline_table);
    end
    @test isapprox(changed / (9 * 20_000), 0.2; atol = 0.01)

    # Weights of 3 and 1 pick the second rule about 25% of the time -
    mix = build(MyEntryMix, (kind = :rules, rules = [19305, 377], weights = [3.0, 1.0]));
    picked_second = 0;
    for draw in 1:20_000
        draw_table!(table, mix, rng);
        if table == open_rule_table(377)
            picked_second += 1;
        end
    end
    @test isapprox(picked_second / 20_000, 0.25; atol = 0.015)
    @test open_rule_table(19305) == [0, 0, 0, 1, 1, 1, 2, 2, 2]
    @test open_rule_table(19305) == reverse(open_rule_table(377))

    # Entrants who bring an unchanged copy of the baseline rule change nothing -
    unchanged = build(MyEntryMix, (kind = :spread, rule = 19280, change = 0.0));
    any_rule = build(MyEntryMix, (kind = :uniform,));
    for boundary in (:hold, :endogenous)
        config = build_open_market_configuration(L = 16, pre = 60, post = 120, seed = 7);
        seat = checked_open_run(config, (refresh_rate = 0.01, noise_volatility = 0.4);
            pre = 60, boundary = boundary, switched = false);
        same = checked_open_run(config, (refresh_rate = 0.01, noise_volatility = 0.4, entry = unchanged);
            pre = 60, boundary = boundary, switched = false);
        from_start = checked_open_run(config, (refresh_rate = 0.01, noise_volatility = 0.4, entry = unchanged,
            start_from_mix = true); pre = 60, boundary = boundary, switched = false);
        varied = checked_open_run(config, (refresh_rate = 0.01, noise_volatility = 0.4, entry = any_rule);
            pre = 60, boundary = boundary, switched = false);
        @test same_run(seat.result, same.result)
        @test same_run(seat.result, from_start.result)
        @test seat.observer.history[:, 1] == varied.observer.history[:, 1]      # the same players leave
        @test varied.result.sell_fraction != seat.result.sell_fraction
        @test same.observer.history[end, 9] > 0
        @test from_start.observer.history[1, 9] == 14^2
        @test seat.observer.history[end, 9] == 0
    end

    # The entry mix can start later than the turnover -
    config = build_open_market_configuration(L = 16, pre = 60, post = 120, seed = 7);
    seat = checked_open_run(config, (refresh_rate = 0.01,); pre = 60, boundary = :hold, switched = false);
    later = checked_open_run(config, (refresh_rate = 0.01, entry = any_rule, entry_step = 61);
        pre = 60, boundary = :hold, switched = false);
    @test later.result.sell_fraction[1:61] == seat.result.sell_fraction[1:61]
    @test all(iszero, later.observer.history[1:60, 9])
    @test later.observer.history[end, 9] > 0
    @test later.result.sell_fraction != seat.result.sell_fraction

    # Tracking counts the players who brought one rule -
    half = build(MyEntryMix, (kind = :rules, rules = [19280, 19286], weights = [0.5, 0.5]));
    mixed = checked_open_run(config, (refresh_rate = 0.02, entry = half, entry_step = 61, track_rule = 19286);
        pre = 60, boundary = :hold, switched = false);
    history = mixed.observer.history;
    @test all(iszero, history[1:60, 10])
    @test 0 < history[end, 10] < history[end, 9]
    @test isapprox(history[end, 10] / history[end, 9], 0.5; atol = 0.15)
end

@testset "Trading hours" begin
    config = build_open_market_configuration(L = 16, pre = 60, post = 140, seed = 7);
    settings = (refresh_rate = 0.01, noise_volatility = 0.4, contrarian_fraction = 0.1);
    hours = merge(settings, (regular_steps = 30, closed_steps = 20));

    # Closed hours at full activity change nothing -
    always = checked_open_run(config, settings; pre = 60, boundary = :endogenous, switched = true);
    full = checked_open_run(config, merge(hours, (closed_activity = 1.0,)); pre = 60, boundary = :endogenous, switched = true);
    @test same_run(always.result, full.result)
    expected_hours = zeros(200);
    for t in 1:200
        if mod(t - 1, 50) < 30
            expected_hours[t] = 1.0;
        end
    end
    @test full.observer.history[:, 11] == expected_hours

    # With no after-hours activity: no orders, no arrivals, and no noise, so the quote stays -
    shut = checked_open_run(config, merge(hours, (closed_activity = 0.0,)); pre = 60, boundary = :endogenous, switched = true);
    closed = closed_step_indices(shut.observer.history);
    regular = setdiff(1:200, closed);
    result = shut.result;
    @test all(iszero, result.executed_buys[closed])
    @test all(iszero, result.executed_sells[closed])
    @test all(iszero, shut.observer.history[closed, 1])
    @test all(iszero, shut.observer.history[closed, 4])
    @test result.prices[closed.+1] == result.prices[closed]
    @test any(result.sell_fraction[closed.+1] .!= result.sell_fraction[closed])   # intentions still update
    @test sum(shut.observer.history[closed, 12]) > 0
    @test all(iszero, shut.observer.history[regular, 12])

    # Reduced activity fills fewer orders while the exchange is closed -
    reduced = checked_open_run(config, merge(hours, (closed_activity = 0.2,)); pre = 60, boundary = :endogenous, switched = true);
    control = checked_open_run(config, merge(hours, (closed_activity = 0.2,)); pre = 60, boundary = :endogenous, switched = false);
    filled = reduced.result.executed_buys .+ reduced.result.executed_sells;
    @test 0 < mean(filled[closed]) < 0.5 * mean(filled[regular])
    @test reduced.result.prices[1:61] == control.result.prices[1:61]
    @test reduced.observer.history[:, [1, 4]] == control.observer.history[:, [1, 4]]
end

@testset "Technical traders inside the grid" begin
    config = build_open_market_configuration(L = 16, pre = 60, post = 140, seed = 7);

    # Every mechanism off: the run with no observer -
    for boundary in (:hold, :endogenous)
        for switched in (true, false)
            activation_step = 201;
            if switched == true
                activation_step = 61;
            end
            base = simulate(config; clearing = :reserve, minority_population = :interior, boundary_mode = boundary,
                rule_activation_step = activation_step, snapshot_steps = [60], verbose = false,
                interior_technical_fraction = 0.1);
            off = checked_open_run(config, (interior_technical_fraction = 0.1,); pre = 60, boundary = boundary, switched = switched);
            @test same_run(base, off.result)
        end
    end
    cells = _interior_technical_cells(config, 0.1);
    @test length(cells) == round(Int, 0.1 * 14^2)

    # With every mechanism on, a technical seat never takes another rule -
    mix = build(MyEntryMix, (kind = :rules, rules = [19280, 19286], weights = [0.5, 0.5]));
    everything = (refresh_rate = 0.05, noise_volatility = 0.4, contrarian_fraction = 0.3, fresh_fraction = 0.3,
        fresh_step = 100, entry = mix, start_from_mix = true, track_rule = 19286, interior_technical_fraction = 0.1);
    held = checked_open_run(config, everything; pre = 60, boundary = :hold, switched = true, snapshot_steps = [60, 150, 200]);
    observer = held.observer;
    other_rule = observer.is_contrarian .| observer.has_own_rule .| observer.is_fresh .| observer.starting_contrarians;
    @test count(observer.is_technical) == length(cells)
    @test any(observer.is_technical .& other_rule) == false
    for (row, col) in cells
        @test observer.is_technical[row, col] == true
        for step in (60, 150, 200)
            @test held.result.frames[step][row, col] == 1                        # held: always Hold
        end
    end
    @test sum(observer.history[:, 1]) > 0
    @test maximum(observer.history[:, 9]) <= 14^2 - length(cells)

    # Held technical traders and the seat's rule: closed and open markets share their intentions -
    closed = checked_open_run(config, (interior_technical_fraction = 0.1,); pre = 60, boundary = :hold, switched = true);
    opened = checked_open_run(config, (interior_technical_fraction = 0.1, refresh_rate = 0.05, noise_volatility = 0.4);
        pre = 60, boundary = :hold, switched = true);
    @test closed.result.sell_fraction == opened.result.sell_fraction
    @test closed.result.frames == opened.result.frames
    @test closed.result.prices != opened.result.prices

    # Active technical traders respond to the price -
    active = checked_open_run(config, everything; pre = 60, boundary = :endogenous, switched = true, snapshot_steps = [60, 150, 200]);
    control = checked_open_run(config, everything; pre = 60, boundary = :endogenous, switched = false);
    left_hold = false;
    for (row, col) in cells
        for step in (150, 200)
            if active.result.frames[step][row, col] != 1
                left_hold = true;
            end
        end
    end
    @test left_hold == true
    @test active.result.prices[1:61] == control.result.prices[1:61]
    @test active.observer.history[:, [1, 4]] == control.observer.history[:, [1, 4]]
    @test any(active.observer.is_technical .& (active.observer.is_contrarian .| active.observer.has_own_rule)) == false
end

@testset "Intention updates while the exchange is closed" begin
    config = build_open_market_configuration(L = 16, pre = 60, post = 140, seed = 7);
    settings = (refresh_rate = 0.01, noise_volatility = 0.4, regular_steps = 30, closed_steps = 20, closed_activity = 0.2);
    full = checked_open_run(config, settings; pre = 60, boundary = :endogenous, switched = true);
    closed = closed_step_indices(full.observer.history);
    regular = setdiff(1:200, closed);
    @test all(iszero, full.observer.history[:, 13])

    # No attention: intentions stay while the exchange is closed -
    asleep = checked_open_run(config, merge(settings, (closed_attention = 0.0,)); pre = 60, boundary = :endogenous, switched = true);
    result = asleep.result;
    @test result.prices[1:31] == full.result.prices[1:31]                       # the same market until the first close
    @test result.sell_fraction[closed.+1] == result.sell_fraction[closed]
    @test result.buy_fraction[closed.+1] == result.buy_fraction[closed]
    @test any(result.sell_fraction[regular.+1] .!= result.sell_fraction[regular])
    @test all(==(14^2), asleep.observer.history[closed, 13])
    @test all(iszero, asleep.observer.history[regular, 13])

    # Partial attention: about 70% of the traders keep their intention at each closed step -
    some = checked_open_run(config, merge(settings, (closed_attention = 0.3,)); pre = 60, boundary = :endogenous, switched = true);
    control = checked_open_run(config, merge(settings, (closed_attention = 0.3,)); pre = 60, boundary = :endogenous, switched = false);
    @test 0.6 < mean(some.observer.history[closed, 13]) / 14^2 < 0.8
    @test any(some.result.sell_fraction[closed.+1] .!= some.result.sell_fraction[closed])
    @test some.observer.history[:, [1, 4, 13]] == control.observer.history[:, [1, 4, 13]]

    # The slow clock: all traders wait between update steps -
    slow = checked_open_run(config, merge(settings, (closed_update_every = 5,)); pre = 60, boundary = :endogenous, switched = true);
    result = slow.result;
    waiting = Int64[];
    for t in closed
        closed_step = mod(t - 1, 50) - 30 + 1;
        if closed_step % 5 != 0
            push!(waiting, t);
        end
    end
    updating = setdiff(closed, waiting);
    @test length(waiting) == 4 * 16
    @test result.prices[1:31] == full.result.prices[1:31]
    @test result.sell_fraction[waiting.+1] == result.sell_fraction[waiting]
    @test result.buy_fraction[waiting.+1] == result.buy_fraction[waiting]
    @test all(==(14^2), slow.observer.history[waiting, 13])
    @test all(iszero, slow.observer.history[setdiff(1:200, waiting), 13])
    @test any(result.sell_fraction[updating.+1] .!= result.sell_fraction[updating])

    # The trading day of the paper: 390 regular steps and 105 update steps in one night -
    day = build_open_market_configuration(L = 12, pre = 1440, post = 1440, seed = 7);
    paper = checked_open_run(day, merge((refresh_rate = 1e-3, noise_volatility = 0.4), PAPER_TRADING_HOURS);
        pre = 1440, switched = false);
    @test sum(paper.observer.history[:, 11]) == 2 * 390
    @test count(iszero, paper.observer.history[391:1440, 13]) == 105

    # The noise can be switched off overnight while arrivals follow closed_activity -
    quiet = checked_open_run(config, merge(settings, (closed_noise = 0.0,)); pre = 60, boundary = :endogenous, switched = true);
    @test all(iszero, quiet.observer.history[closed, 4])
    @test any(!iszero, quiet.observer.history[regular, 4])
    @test quiet.observer.history[closed, 1] == full.observer.history[closed, 1]
end
