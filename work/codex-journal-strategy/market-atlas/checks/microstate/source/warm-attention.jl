# Limit expected opportunities to consult neighbors without changing policy maps or the news feed.
include("warm-run.jl")
const AUDIENCE = 8192
const CONSULT = (:allowed,:eligible,:consulted,:available_signal,:used_signal,:changed_move)

# Each stored observation covers a complete simulated minute after warm-up.
function social_update(c,limit,start)
    p = min(1.0,limit/c.population)
    fixed = get(c,:fixed,false)
    n = c.population÷2 # seats on one exchange
    rng = Xoshiro(c.seed+17_000_000)
    @assert iseven(limit) && c.population==2c.side^2
    access = ntuple(_->randperm(rng,n).<=min(n,limit÷2),2) # exactly half of the cap on each exchange
    @assert all(x->count(x)==min(n,limit÷2),access)
    tallies = zeros(Int,LENGTH_MEASURED÷60,length(CONSULT))
    @assert 0<=p<=1

    # Preserve all link draws and consult the same policy at the neutral signal when attention lapses.
    function neighbors!(pilot,orders,moves)
        j = cld(pilot.markets[1].steps+1-start,60) # first second of measurement belongs to minute one
        allowed = eligible = consulted = available_signal = used_signal = changed_move = 0

        # Both venues observe only their own social graph.
        for (h,m) in pairs(pilot.markets)
            g = m.graph
            reset,out,move = pilot.resets[h],orders[h],moves[h]

            # Compare persistent seat access with a fresh opportunity on every update.
            @inbounds for i in eachindex(m.colors)
                links = g.followed[i]
                weights = g.attention[i]
                seen = 0

                # Keep attention probabilities and random streams for each individual link.
                for k in eachindex(links)
                    seen += ifelse(rand(m.attentionrng)<weights[k],m.lastcolors[links[k]],0)
                end
                draw = rand(m.newsrng) # independent stream unused in the original model
                listen = fixed ? access[h][i] : draw<p
                visible = ifelse(listen,seen,0)
                s = m.colors[i]
                x = decide(s,m.waiting[i],reset[i],Int(move[i]),visible,length(links),m.rules,i,m.powers)
                m.colors[i] = x
                out[i] = ifelse(abs(x)==2,sign(x),0) # orders require a buy or sell endpoint

                # Count only policy decisions that can use the neighbor input, before any order is sent.
                active = !m.waiting[i] && abs(s)<2 && iszero(move[i])
                informative = active && 2abs(seen)>=max(length(links),1) # ties round away from zero
                allowed += listen
                eligible += active
                consulted += active && listen
                available_signal += informative
                used_signal += informative && listen

                # Compare the chosen action to that investor's own policy at zero on this update.
                if informative && listen
                    neutral = decide(s,false,reset[i],0,0,length(links),m.rules,i,m.powers)
                    changed_move += x!=neutral
                end
            end
        end

        # The opportunity totals are secondary diagnostics and never affect a subsequent decision.
        if j>0
            tallies[j,1] += allowed
            tallies[j,2] += eligible
            tallies[j,3] += consulted
            tallies[j,4] += available_signal
            tallies[j,5] += used_signal
            tallies[j,6] += changed_move
        end
    end
    return neighbors!,tallies
end

# Start with the ordinary warm-up and retain every completed trajectory and every miss.
function social_case(c,folder)
    output = joinpath(folder,"path-$(c.seed).csv.gz")

    # Validate the unlimited control on any start with an archived counterpart.
    if !isfile(output)
        env = environment(c,0)
        update!,counts = social_update(c,c.limit,env.start)
        path = simulate(env,folder;advance=accelerated(c,update!))
        p = min(1,c.limit/c.population)
        @assert all(0 .<= counts[:,6] .<= counts[:,5] .<= counts[:,3] .<= counts[:,2])
        @assert all(counts[:,5].<=counts[:,4]) && all(counts[:,3].<=counts[:,1])
        @assert abs(sum(counts[:,1])/(LENGTH_MEASURED*c.population)-p)<0.0001

        # Fixed access gives the same total in every minute, including seats with pending orders.
        if get(c,:fixed,false)
            @assert all(==(60min(c.limit,c.population)),counts[:,1])
        end

        # With all gates open the original sequence of eleven minute fields must be identical.
        if p==1
            @assert counts[:,4]==counts[:,5] && counts[:,2]==counts[:,3]
            isfile(c.file) && validate(c,path)
        end
        save_table(output,hcat(path,DataFrame(counts,collect(CONSULT))))
    end
    t = CSV.read(output,DataFrame;ntasks=1)
    s = score(observations(t.price,1),REFERENCE)
    @printf("Completed N=%d, limit=%d, seed=%d, clustering=%.4f, passed=%s\n",
        c.population,c.limit,c.seed,mean(observations(t.price,1).absolute[10:50]),s.accepted)
    flush(stdout)
    return (;c...,extra=0,output,s...)
end

# Preserve the chosen design before sampling and keep earlier batches intact on restart.
function social_batch(name,cases)
    folder = mkpath(joinpath(HOME_RUNS,name))
    plan = DataFrame(cases)
    file = joinpath(folder,"plan.csv")

    # Verify the exact population, graph, policy, seed and opportunity cap.
    if isfile(file)
        @assert isequal(plan,CSV.read(file,DataFrame;ntasks=1))
    else
        save_table(file,plan)
    end
    rows = parallel(c->social_case(c,folder),cases,min(length(cases),Threads.nthreads()))
    save_table(joinpath(folder,"summary.csv"),DataFrame(NamedTuple[rows...]))
end

# Use all starts on the prespecified comparison, with a small exact replay first.
function social_plan(n,limit)
    cases = n<=8192 ? archived_jobs(n) : NamedTuple.(eachrow(CSV.read(
        "checks/large/fixed$n/plan.csv",DataFrame;ntasks=1,stringtype=String)))
    return [merge(c,(;limit)) for c in cases]
end


# Compare fixed seats, fresh attention opportunities and ordinary access under matched public draws.
function planned(n,condition;fresh=false,shift=0)
    @assert condition in (:fixed,:redraw,:unlimited)
    limit = condition==:unlimited ? n : AUDIENCE
    cases = social_plan(n,limit)
    base = 85_331_003+shift # reserve a distinct block of eight previously unused seeds

    # Use the same graph and policy setting on both members of every new pair.
    if fresh
        cases = [merge(c,(;seed=base+4*(j-1),file="unused",group="fresh")) for (j,c) in enumerate(cases)]
    end
    return [merge(c,(;fixed=condition==:fixed)) for c in cases]
end

# Keep each comparison in its own directory with a fixed list of starts.
if abspath(PROGRAM_FILE)==@__FILE__
    mode = only(ARGS)
    @assert mode in ("test","fixed","fixedlarge","confirm","confirmlarge","redrawlarge")

    # Both fixed and refreshed access must reproduce the original simulation with every seat eligible.
    if mode=="test"
        social_batch("allfixed512",planned(512,:fixed))
        social_batch("allredraw512",planned(512,:redraw))
    elseif mode=="fixed"
        @assert isfile(joinpath(HOME_RUNS,"allfixed512","summary.csv"))
        social_batch("fixed32768",planned(32768,:fixed))
    elseif mode=="fixedlarge"
        social_batch("fixed131072",planned(131072,:fixed))
    elseif mode=="redrawlarge"
        social_batch("redraw131072",planned(131072,:redraw))
    else
        n = mode=="confirm" ? 32768 : 131072

        # Keep the same set of starts at both populations for a direct size comparison.
        for condition in (:unlimited,:fixed,:redraw)
            social_batch("fresh-$condition-$n",planned(n,condition;fresh=true))
        end
    end
end
