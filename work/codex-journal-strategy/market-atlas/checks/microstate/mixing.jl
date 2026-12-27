# Average new order counts over all eligible seat assignments with identical inputs by seat.
include("states.jl")

# Replay the exact neighbor observations without consuming draws from the saved state.
function signals(m,v)
    rng = copy(m.attentionrng)
    bins = zeros(Int,length(m.cash))

    # Count every link in the denominator, including neighbors obscured on this update.
    for (j,i) in enumerate(v.people)
        first_link = v.offset[j]
        last_link = v.offset[j+1]-1 # offsets start a new adjacency list
        total = 0

        # Match the original link order, visibility probabilities and synchronous displays.
        for k in first_link:last_link
            visible = rand(rng)<v.weights[k]
            total += visible ? m.lastcolors[v.links[k]] : 0
        end
        degree = last_link-first_link+1
        bins[i] = round(Int,total/max(1,degree),RoundNearestTiesAway)
    end
    return bins
end

# An investor takes a direct headline step when present and otherwise consults their own policy.
@inline function next_color(m,i,bin,move)
    s = m.lastcolors[i]
    return s + (iszero(move) ? DIGITS[m.rules[i,s+2]+1,bin+3] : move) # Julia indices begin at one
end

# Apply the one-share budget test at the opening ask for buyers.
@inline function submits(m,i,x,ask)
    return !m.waiting[i] && ((x==2 && m.cash[i]>=ask) || (x== -2 && m.holdings[i]>=1))
end

# Derive a conditional expectation by counting every investor and destination pair once per group.
function mixing_average(base,obs,rotated,ids,ask)
    actual = shifted = fixed = unchanged_input = 0
    expectation = 0.0
    changes = direct_changed = matched_moved = 0

    # Keep the two exchanges separate and hold the original direct headline moves fixed by seat.
    for (h,m) in pairs(base.env.state.pilot.markets)
        v = base.areas[h]
        r = news_reader(base,h)
        bins = signals(m,v)
        news = obs.headlines[h]
        available = falses(length(m.cash))

        # Group only free, continuing listeners with identical states and headline interpretation.
        for s in -1:1, opposed in (false,true)
            group = [i for i in v.people if m.lastcolors[i]==s && !m.waiting[i] && m.born[i]<base.t &&
                r.contrarians[i]==opposed && iszero(base.env.state.pilot.resets[h][i])]
            isempty(group) && continue
            available[group] .= true
            @assert sort(ids[h][group])==group
            pairs_submitting = 0

            # A uniformly assigned investor has probability 1/group size at each destination.
            for i in group, j in group
                x = next_color(m,i,bins[j],news[j])
                pairs_submitting += submits(m,i,x,ask)
            end
            expectation += pairs_submitting/length(group)

            # A second rotation preserves the exact signal and direct headline input as well.
            for bin in -2:2, move in -1:1
                matched = [i for i in group if bins[i]==bin && news[i]==move]

                # With identical inputs, each investor must make exactly their original choice.
                for (i,j) in zip(matched,circshift(matched,1))
                    matched_moved += i!=j
                    x = next_color(m,i,bins[j],news[j])
                    @assert x==obs.decisions[h][i]
                    unchanged_input += submits(m,i,x,ask)
                end
            end
        end

        # Compare the predicted update with both actual runs and count invariant submissions once.
        for j in eachindex(m.cash)
            i = ids[h][j] # previous seat of the investor now at destination j
            a = obs.decisions[h][j]
            b = rotated.decisions[h][j]
            actual += submits(m,j,a,ask)
            shifted += submits(m,i,b,ask)
            changed = b!=obs.decisions[h][i]
            changes += changed
            direct_changed += changed && news[j]!=news[i]

            # Validate original and rotated policies against independently reconstructed signals.
            if available[j]
                @assert a==next_color(m,j,bins[j],news[j]) && b==next_color(m,i,bins[j],news[j])
            else
                @assert i==j && a==b
                fixed += submits(m,j,a,ask)
            end
        end
    end
    @assert actual==fixed+unchanged_input
    return (;actual,shifted,uniform_mean=fixed+expectation,matched_input=fixed+unchanged_input,
        fixed,changes,direct_changed,matched_moved,gap=fixed+expectation-actual)
end

# Cross-check the analytic calculation against the recorded broker decisions for this exact second.
function diagnose(c,records)
    base,_ = reproduce(c)
    x = deepcopy(base)
    ids = rotate_seats!(x)
    compare_start(x,base,ids)
    obs,rotated = next_choices(base),next_choices(x)
    @assert obs.headlines==rotated.headlines
    original = only(eachrow(filter(row->row.seed==c.seed && row.variant=="restart",records)))
    alternate = only(eachrow(filter(row->row.seed==c.seed && row.variant=="rotate",records)))
    @assert original.first_ask==alternate.first_ask
    test = mixing_average(base,obs,rotated,ids,original.first_ask)
    @assert test.actual==original.orders_first && test.shifted==alternate.orders_first && test.changes==alternate.changes
    return (;c.graph,c.seed,test...)
end

# Check all four saved starts without selecting cases by effect size.
function study()
    cases = audit_cases()
    records = CSV.read(joinpath(OUT,"comparisons.csv"),DataFrame;ntasks=1)
    rows = Vector{NamedTuple}(undef,length(cases))

    # Each replay has private random generators and a separate checkpoint.
    Threads.@threads for i in eachindex(cases)
        rows[i] = diagnose(cases[i],records)
    end
    data = DataFrame(rows)
    prior = CSV.read(joinpath(OUT,"before-final","mixing.csv"),DataFrame;ntasks=1,stringtype=String)
    @assert isequal(prior,data[:,names(prior)]) && all(>(0),data.matched_moved)
    CSV.write(joinpath(OUT,"mixing.csv"),data)
    println("Verified first-second order counts under both assignments for all four starts.")
end

# Run the conditional comparison without changing any archive.
if abspath(PROGRAM_FILE)==@__FILE__
    study()
end
