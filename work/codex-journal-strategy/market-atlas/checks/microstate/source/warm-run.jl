# Extend the prehistory while preserving the seven checks and the recorded public inputs.
include("warm-core.jl")
include("population-plan.jl")
using Random, Serialization # independent prehistory and resumable checkpoints
const HOME_RUNS = "checks/warm"
const LENGTH_MEASURED = 6*390*60 # six sessions on the internal one-second clock
const EXTRA = 3DAY_TWO_CLOSE # add three old warm-ups before the original run
const EXTRA_SEED = 9_000_000
const COUNTER_NAMES = (:first_fills,:rapid,:later,:first_net,:rapid_net,:later_net,
    :entrant_fills,:first_ever,:delayed,:stale_first,:founder_fills,:first_founder,:opposite)

# Track previous fills by seat and birth time. Replacements start with no prior trade.
function observe_trades(c,start)
    last = (zeros(Int,c.side^2),zeros(Int,c.side^2))
    side = (zeros(Int,c.side^2),zeros(Int,c.side^2))
    counts = zeros(Int,length(COUNTER_NAMES))

    # Run before the old occupant can be replaced after its last fill.
    function record!(markets,fills,t)

        # Classify each fill using the last execution of the same account.
        for f in fills
            h,i = f.home,f.trader
            prev = last[h][i]
            birth = markets[h].born[i]
            initial = prev <= birth # no previous fill of this account
            k = initial ? 1 : (t-prev==1 ? 2 : 3)
            counts[k] += 1
            counts[k+3] += f.side # positive when the investor purchases
            counts[7] += birth > start
            counts[8] += prev==0
            counts[9] += f.submitted<t
            counts[10] += initial && birth<=start
            counts[11] += birth==0
            counts[12] += initial && birth==0
            counts[13] += !initial && f.side == -side[h][i]
            last[h][i] = t
            side[h][i] = f.side
        end
    end
    return (;record!,counts,last)
end

# Use an independent prefix, followed by the archived sequence including its original warm-up.
function environment(c,extra)
    start = extra+DAY_TWO_CLOSE
    inputs = Engine.construct_inputs(c)
    base = Engine.initial_state(inputs,c,c.seed)
    a = base.readers
    b = Engine.newsreaders(20_000+c.seed,:off,:variable;seats=c.side^2,sessions=8)
    prefix_seed = c.seed+EXTRA_SEED

    # Only the public score and the entry probabilities are shared by the exchanges.
    if extra>0
        prefix = Engine.newsreaders(prefix_seed,:bursts,:variable;seats=1,sessions=cld(extra,390*60))
        a.scores = vcat(prefix.scores[1:extra],a.scores)
        a.entrant_chance = vcat(prefix.entrant_chance[1:extra],a.entrant_chance)
    end
    @assert length(a.scores)==start+LENGTH_MEASURED
    b.scores = a.scores
    b.entrant_chance = a.entrant_chance
    a.minute_share = zeros(cld(length(a.scores),60))
    b.minute_share = zeros(length(a.minute_share))
    history = [inputs.mixes[x] for x in a.scores]
    entry = Engine.EntryPulse(true,history,zeros(Int,3),0)
    event = Engine.WeightedEarnings(entry,b,Engine.attention_chance(c),zeros(Int,2),zeros(2),
        zeros(Int,2),zeros(Int,2),zeros(Int,2))

    # Reset only the external draws at the join. Keep each dealer's cash and reserve shares intact.
    prior! = Engine.postingrule(prefix_seed,c.width,"common")
    normal! = base.prepare!
    function schedule!(pilot,t)

        # Switch dealer draws at the boundary of the old warm-up.
        if t<=extra
            prior!(pilot,t)
        else

            # Continue with the original draws and actual reserves inherited from the prefix.
            if t==extra+1 && extra>0
                copyto!(normal!.idle_cash,prior!.idle_cash)
                copyto!(normal!.idle_shares,prior!.idle_shares)
            end
            normal!(pilot,t-extra)
        end
    end
    shadow = (Xoshiro(40_000+prefix_seed),Xoshiro(50_000+prefix_seed))
    audit = observe_trades(c,start)
    state = merge(base,audit,(;prepare! = schedule!,entries=Ref(0),shocks=extra>0 ? shadow : base.shocks))
    return (;state,event,original_shocks=base.shocks,start,extra,c)
end

# Build an independent end-state check for all original public random draws.
function verify_drivers(env)
    c = env.c
    original = Engine.newsreaders(c.seed,:bursts,:variable;seats=1,sessions=8)
    @assert original.scores==env.state.readers.scores[env.extra+1:end]
    @assert original.entrant_chance==env.state.readers.entrant_chance[env.extra+1:end]
    offers = Xoshiro(90_000+c.seed)
    shocks = (Xoshiro(40_000+c.seed),Xoshiro(50_000+c.seed))

    # Replay all dealer shock and common review draws independently of the transactions.
    for t in eachindex(original.scores)
        randn(shocks[1])
        randn(shocks[2])

        # One fraction draw at the opening and at each stochastic review.
        if t==1 || (c.width>0 && rand(offers)<1/Engine.MEAN_SPELL_SECONDS)
            randn(offers)
        end
    end
    @assert offers==env.state.prepare!.normal!.rngs[1] && shocks==env.state.shocks
end

# Write via a temporary file so a partial trajectory cannot pass the filter.
function save_table(path,data)
    CSV.write(path*".part",data;compress=endswith(path,".gz"))
    mv(path*".part",path;force=true)
end

# Count distinct seat identities for one minute and one full measurement window.
function recorder(c)
    empty_flags() = (falses(c.side^2),falses(c.side^2))
    return (;ever=empty_flags(),active=empty_flags(),rows=NamedTuple[])
end

# Continue time without altering private policies, births, liquidity or queue ages.
function simulate(env,folder;advance=accelerated(env.c))
    (;state,event,start,extra,c) = env
    clock = time_ns()
    a,b = state.pilot.markets
    r = recorder(c)
    price = Engine.dealerquotes(state.pilot).reference
    purchases = sales = buys = sells = strong = 0
    depth = 0.0
    stop = start+LENGTH_MEASURED
    warm = NamedTuple[]

    # Keep one continuous history through all phases.
    for t in 1:stop

        # Draw the original sequence of shocks after the independent prehistory.
        if t==extra+1 && extra>0
            state = merge(state,(;shocks=env.original_shocks))
        end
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

            # Keep all measured minutes and separate, complete warm-up minutes.
            if k>0
                push!(r.rows,(;row...,trading=sum(count,r.active),covered=sum(count,r.ever)))
                fill!(r.active[1],false)
                fill!(r.active[2],false)
            elseif t>=60
                push!(warm,row)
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
        if t%12000==0 || t==start || t==stop
            @printf("N=%d seed=%d step=%d of %d elapsed=%.1f s\n",c.population,c.seed,t,stop,(time_ns()-clock)/1e9)
            flush(stdout)
        end

        # Keep the measured starting state for later paired interventions.
        if t==start
            checkpoint = joinpath(folder,"state-$(c.seed).jls")
            serialize(checkpoint*".part",(;state,event,price,start,extra,c))
            mv(checkpoint*".part",checkpoint;force=true)
            save_table(joinpath(folder,"pre-$(c.seed).csv.gz"),DataFrame(warm))
        end
    end
    verify_drivers(merge(env,(;state)))
    @assert length(r.rows)==2340 && a.steps==b.steps==stop
    return DataFrame(r.rows)
end

# Compare the recorder to archived minute-level results before using the longer warm-up.
function validate(c,t)
    record = CSV.read(c.file,DataFrame;ntasks=1)
    @assert isequal(record[:,SERIES],t[:,SERIES])
    @assert score(observations(t.price,1),REFERENCE).accepted==score(observations(record.price,1),REFERENCE).accepted
end

# Keep independent attempts separate and log failures without substituting data.
function execute(c,extra,folder)
    output = joinpath(folder,"path-$(c.seed).csv.gz")

    # Use each case once and keep the completed result intact.
    if !isfile(output)
        try
            t = simulate(environment(c,extra),folder)
            extra==0 && isfile(c.file) && validate(c,t)
            save_table(output,t)
        catch err

            # Preserve the failure and propagate any implementation error.
            write(output*".error",sprint(showerror,err,catch_backtrace()))
            rethrow()
        end
    end
    t = CSV.read(output,DataFrame;ntasks=1)
    result = score(observations(t.price,1),REFERENCE)
    return (;c...,extra,output,result...)
end

# Verify the planned input list on a restart and cache each complete measurement separately.
function batch(name,cases,extra)
    folder = mkpath(joinpath(HOME_RUNS,name))
    plan = DataFrame([(;c...,extra) for c in cases])
    path = joinpath(folder,"plan.csv")

    # Never mix two population sizes, seed lists or timing plans under one folder.
    if isfile(path)
        @assert isequal(plan,CSV.read(path,DataFrame;ntasks=1))
    else
        save_table(path,plan)
    end
    records = parallel(c->execute(c,extra,folder),cases,min(Threads.nthreads(),length(cases)))
    results = DataFrame(NamedTuple[records...])
    save_table(joinpath(folder,"summary.csv"),results)
    println(name," complete, ",sum(results.accepted)," of ",nrow(results)," passed.")
    flush(stdout)
end

# Run the two checks before launching the eight large pairs.
if abspath(PROGRAM_FILE)==@__FILE__
    mode = only(ARGS)
    @assert mode in ("test","large")

    # The short validation set spans all four graph types.
    if mode=="test"
        batch("replay512",archived_jobs(512),0)
        batch("long512",archived_jobs(512)[1:1],EXTRA)
    else
        @assert isfile(joinpath(HOME_RUNS,"replay512","summary.csv"))
        @assert isfile(joinpath(HOME_RUNS,"long512","summary.csv"))
        plan = CSV.read("checks/large/fixed131072/plan.csv",DataFrame;ntasks=1,stringtype=String)
        batch("long131072",NamedTuple.(eachrow(plan)),EXTRA)
    end
end
