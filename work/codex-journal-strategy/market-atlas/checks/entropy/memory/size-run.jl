# Score six complete sessions at the original one-minute resolution.
include("size-route.jl")

# Continue time without altering private policies, births, liquidity or queue ages.
function minutes(env,advance)
    (;state,event,start,extra,c) = env
    clock = time_ns()
    a,b = state.pilot.markets
    r = recorder(c)
    price = Engine.dealerquotes(state.pilot).reference
    purchases = sales = buys = sells = strong = 0
    depth = 0.0
    stop = start+LENGTH_MEASURED
    @assert extra==0

    # Keep one continuous history through all phases.
    for t in 1:stop

        # Advance the original public clock, including the full warm-up.
        step = advance(state,t,event;max_news_probability=event.max_probability)

        # Record the closing fill even if the next few steps have no executions.
        if !isempty(step.fills)
            price = last(step.fills).price
        end
        purchases += count(f->f.side>0,step.fills)
        sales += count(f->f.side<0,step.fills)
        buys += step.submitted_buys
        sells += step.submitted_sells
        strong += abs(state.readers.scores[t])==0.75
        depth += a.dealer.shares+b.dealer.shares

        # Recover the pre-settlement pool and retain participation during measurement.
        for f in step.fills
            depth += f.side

            # Count seats rather than orders within each measurement interval.
            if t>start
                r.active[f.home][f.trader] = true
                r.ever[f.home][f.trader] = true
            end
        end

        # The first warm-up interval can be short. All measured intervals contain 60 steps.
        if rem(t-start,60)==0
            k = div(t-start,60)
            count_data = NamedTuple{COUNTER_NAMES}(Tuple(state.counts))
            @assert sum(state.counts[1:3])==purchases+sales && sum(state.counts[4:6])==purchases-sales
            @assert state.counts[8]<=state.counts[1] && state.counts[12]<=state.counts[8]
            row = (;minute=k,price,purchases,sales,buys,sells,posted=depth/60,strong,
                sell_moves=sum(event.sells),buy_moves=sum(event.buys),entries=state.entries[],count_data...)

            # Omit the initial history and retain every full minute of measurement.
            if k>0
                push!(r.rows,(;row...,trading=sum(count,r.active),covered=sum(count,r.ever)))
                fill!(r.active[1],false)
                fill!(r.active[2],false)
            end
            purchases = sales = buys = sells = strong = 0
            depth = 0.0
            state.entries[] = 0
            fill!(state.counts,0)

            # Reset only the event counters. They have no role in decisions.
            for v in (event.sells,event.buys,event.newcomer_moves,event.expected,event.eligible)
                fill!(v,0)
            end
        end

        # Publish progress without showing any prices.
        if t%30000==0 || t==start || t==stop
            @printf("N=%d K=%d seed=%d step=%d of %d elapsed=%.1f s\n",c.population,c.limit,c.seed,t,stop,(time_ns()-clock)/1e9)
            flush(stdout)
        end


    end
    verify_drivers(merge(env,(;state)))
    @assert length(r.rows)==2340 && a.steps==b.steps==stop
    return DataFrame(r.rows)
end


# Verify both the dense random stream and the sparse bookkeeping before using the shorter shuffle.
function compare_control(c)
    env = environment(c,0)
    t = minutes(env,efficient(c;legacy=true,check=true)(env))
    id = c.limit==512 ? "legacy" : "restricted"
    folder = mkpath(joinpath(TRIALS,id))
    path = joinpath(folder,"path-$(c.seed).csv.gz")

    # Generate the restricted control with the original engine and the same fixed listeners.
    if !isfile(path)
        social_case(c,folder)
    end
    saved = CSV.read(path,DataFrame;ntasks=1)
    @assert isequal(saved[:,names(t)],t)
    return score(observations(t.price,1),REFERENCE).accepted
end

# Populate eight test markets with four graphs and two access levels.
function software_checks()
    complete = planned(512,:fixed)
    cases = [merge(c,(;limit)) for limit in (512,128) for c in complete]
    hits = parallel(compare_control,cases,8)
    @assert count(identity,hits[1:8])==2
    println("All 26 columns identical across all 16 histories. Passes ",hits)
end

# Keep validation separate from market sampling.
if abspath(PROGRAM_FILE)==@__FILE__
    software_checks()
end
