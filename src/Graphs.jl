# ------------------------------------------------------------------------------------------------ #
# Graphs.jl
#
# The four social graphs. A social graph is directed: `followed[i]` lists the traders that trader `i`
# follows, and a trader with many followers appears in the lists of many other traders. Each method
# of `_followlists(kind, data, rng)` runs in time proportional to the number of links.
#
# Public functions:
#
#   followercounts(graph)                     the number of followers of each trader
#   mostfollowed(graph, number; skip, seed)   the traders ranked by followers, from most to fewest
#   groupfollowers(graph, group)              the links into a group, and the links from outside it
#
# Private helpers:
#
#   _poisson(rng, mean)                       a Poisson random number
#   _numberfollowed(rng, mean, most)          the number of traders that one trader follows
#   _followlists(kind, data, rng)             the follow lists of one kind of graph (four methods)
# ------------------------------------------------------------------------------------------------ #

"""
    _poisson(rng::AbstractRNG, mean::Float64) -> Int64

Draw a Poisson random number with the given mean. Uniform random numbers are multiplied together until
the product falls below `exp(-mean)`, and the result is the number of draws minus one: the number of draws
after which the product was still at or above `exp(-mean)`. For a mean above about 745, the number
`exp(-mean)` rounds to `0.0` and the loop never ends, so the builders of the random and the
preferential-attachment graphs accept a mean of at most `700`. This helper is private to the
`_followlists(...)` methods.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mean::Float64`: the mean of the distribution, greater than `0` and at most `700`.

### Returns
- `Int64`: a draw from the Poisson distribution, `0` or more.

### Example
```julia
SocialGraphMarkets._poisson(Xoshiro(1), 4.0)
```
"""
function _poisson(rng::AbstractRNG, mean::Float64)::Int64

    # multiply uniform draws until the product falls below exp(-mean) -
    limit = exp(-mean) # the product must fall below this number
    product = rand(rng) # the product of the uniform draws so far
    count = 0 # the number of draws that kept the product at or above the limit
    while (product >= limit)
        count += 1
        product *= rand(rng)
    end

    return count
end

"""
    _numberfollowed(rng::AbstractRNG, mean::Float64, most::Int64) -> Int64

Draw the number of traders that one trader follows: a Poisson draw with the given mean, at least `1`,
and at most `most`, the number of traders available to follow. This helper is private to the
`_followlists(...)` methods.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mean::Float64`: the mean number of traders followed.
- `most::Int64`: the number of traders available to follow, at least `1`.

### Returns
- `Int64`: the number followed, from `1` to `most`.

### Example
```julia
SocialGraphMarkets._numberfollowed(Xoshiro(1), 4.0, 100)
```
"""
function _numberfollowed(rng::AbstractRNG, mean::Float64, most::Int64)::Int64

    # draw the number, then keep it between 1 and the number available -
    number = _poisson(rng, mean)
    if (number < 1)
        number = 1
    end
    if (number > most)
        number = most
    end

    return number
end

"""
    _followlists(kind::GridSocialGraph, data::NamedTuple, rng::AbstractRNG) -> Vector{Vector{Int64}}

Build the follow lists of the grid. The `number_of_traders` traders sit on a square grid, `side` traders
wide, that wraps around at its edges. Trader `k` sits in row `r` and column `c`, with
`k = (r - 1) ⋅ side + c`, and follows the traders up, down, left, and right of it. The random number
generator is not used.

### Arguments
- `kind::GridSocialGraph`: the kind of graph.
- `data::NamedTuple`: the settings, with `number_of_traders`, a square number at least `9`.
- `rng::AbstractRNG`: the random number generator.

### Returns
- `Vector{Vector{Int64}}`: entry `i` lists the 4 traders that trader `i` follows.

### Throws
- `ArgumentError`: `number_of_traders` is not a square number at least `9`.

### Example
```julia
SocialGraphMarkets._followlists(GridSocialGraph(), (number_of_traders = 16,), Xoshiro(1))
```
"""
function _followlists(kind::GridSocialGraph, data::NamedTuple, rng::AbstractRNG)::Vector{Vector{Int64}}

    # initialize -
    N = data.number_of_traders # the number of traders
    side = isqrt(N) # the side of the square: isqrt is the whole-number square root

    # check the settings: a square with 4 different neighbors for each trader -
    if (side * side != N || side < 3)
        throw(ArgumentError("a grid needs a square number of traders, at least 9"))
    end

    # each trader follows the 4 traders around it; mod1 wraps 0 around to side and side + 1 around to 1 -
    followed = Vector{Vector{Int64}}(undef, N) # trader i => the traders it follows
    for r in 1:side
        for c in 1:side
            k = (r - 1) * side + c # the trader in row r, column c
            up = (mod1(r - 1, side) - 1) * side + c
            down = (mod1(r + 1, side) - 1) * side + c
            left = (r - 1) * side + mod1(c - 1, side)
            right = (r - 1) * side + mod1(c + 1, side)
            followed[k] = [right, left, down, up]
        end
    end

    return followed
end

"""
    _followlists(kind::RandomSocialGraph, data::NamedTuple, rng::AbstractRNG) -> Vector{Vector{Int64}}

Build the follow lists of the random graph. Each trader follows a Poisson number of traders, with mean
`mean_followed`, at least `1` and at most `number_of_traders - 1`. Each target is drawn at random from all
traders, and drawn again when the target is the trader itself or is already followed, so the time grows in
proportion to the number of links.

### Arguments
- `kind::RandomSocialGraph`: the kind of graph.
- `data::NamedTuple`: the settings, with `number_of_traders` (at least `2`) and `mean_followed`, a real
  number from `1` to the smaller of `number_of_traders - 1` and `700`. The bound `700` keeps the limit
  `exp(-mean_followed)` of `_poisson(...)` a positive `Float64`; above a mean of about `745` the limit is
  `0.0`, and the loop of `_poisson(...)` would never end.
- `rng::AbstractRNG`: the random number generator.

### Returns
- `Vector{Vector{Int64}}`: entry `i` lists the traders that trader `i` follows.

### Throws
- `ArgumentError`: `mean_followed` is not between `1` and the smaller of `number_of_traders - 1` and
  `700`.

### Example
```julia
SocialGraphMarkets._followlists(RandomSocialGraph(), (number_of_traders = 100, mean_followed = 4), Xoshiro(1))
```
"""
function _followlists(kind::RandomSocialGraph, data::NamedTuple, rng::AbstractRNG)::Vector{Vector{Int64}}

    # initialize -
    N = data.number_of_traders # the number of traders
    meanfollowed = data.mean_followed # the Poisson mean of the number of traders that a trader follows
    followed = Vector{Vector{Int64}}(undef, N) # trader i => the traders it follows

    # check the mean: at least one trader, at most every other trader, and at most 700 for _poisson; NaN fails too -
    if ((1.0 <= meanfollowed && meanfollowed <= N - 1 && meanfollowed <= 700.0) == false)
        throw(ArgumentError("mean_followed must be between 1 and the smaller of number_of_traders - 1 = $(N - 1) and 700, but it is $(meanfollowed)"))
    end

    # each trader in turn -
    for i in 1:N
        number = _numberfollowed(rng, Float64(meanfollowed), N - 1) # how many traders i follows
        followed[i] = Int64[]

        # draw targets until i follows the number it needs; a short list is quick to scan for repeats -
        while (length(followed[i]) < number)
            target = rand(rng, 1:N)
            if (target != i && !(target in followed[i]))
                push!(followed[i], target)
            end
        end
    end

    return followed
end

"""
    _followlists(kind::PreferentialSocialGraph, data::NamedTuple, rng::AbstractRNG) -> Vector{Vector{Int64}}

Build the follow lists of the preferential-attachment graph. The traders join in a random order. The first
trader to join follows no one. Each later trader follows a Poisson number of the traders who joined before
it, with mean `mean_followed`, at least `1`. One vector, the pool, holds each joined trader once, plus once
for each of its followers. Each target is drawn uniformly from the pool, so a trader is picked with a
chance proportional to `1 +` its followers, and drawn again when it is already followed. The time grows in
proportion to the number of links.

### Arguments
- `kind::PreferentialSocialGraph`: the kind of graph.
- `data::NamedTuple`: the settings, with `number_of_traders` (at least `2`) and `mean_followed`, a real
  number from `1` to the smaller of `number_of_traders - 1` and `700`. The bound `700` keeps the limit
  `exp(-mean_followed)` of `_poisson(...)` a positive `Float64`; above a mean of about `745` the limit is
  `0.0`, and the loop of `_poisson(...)` would never end.
- `rng::AbstractRNG`: the random number generator.

### Returns
- `Vector{Vector{Int64}}`: entry `i` lists the traders that trader `i` follows.

### Throws
- `ArgumentError`: `mean_followed` is not between `1` and the smaller of `number_of_traders - 1` and
  `700`.

### Example
```julia
SocialGraphMarkets._followlists(PreferentialSocialGraph(), (number_of_traders = 100, mean_followed = 4), Xoshiro(1))
```
"""
function _followlists(kind::PreferentialSocialGraph, data::NamedTuple, rng::AbstractRNG)::Vector{Vector{Int64}}

    # initialize -
    N = data.number_of_traders # the number of traders
    meanfollowed = data.mean_followed # the Poisson mean of the number of traders that a trader follows

    # check the mean: at least one trader, at most every other trader, and at most 700 for _poisson; NaN fails too -
    if ((1.0 <= meanfollowed && meanfollowed <= N - 1 && meanfollowed <= 700.0) == false)
        throw(ArgumentError("mean_followed must be between 1 and the smaller of number_of_traders - 1 = $(N - 1) and 700, but it is $(meanfollowed)"))
    end

    followed = Vector{Vector{Int64}}(undef, N) # trader i => the traders it follows
    order = shuffle(rng, collect(1:N)) # the order in which the traders join
    pool = Int64[] # each joined trader once, plus once for each of its followers
    sizehint!(pool, N * (1 + meanfollowed)) # room for the traders and their links

    joined = 0 # the number of traders who have joined so far

    # each trader joins in turn and follows some of the traders who joined before it -
    for i in order
        followed[i] = Int64[]
        if (joined > 0) # the first trader to join follows no one
            number = _numberfollowed(rng, Float64(meanfollowed), joined) # how many traders i follows

            # draw targets from the pool until i follows the number it needs -
            while (length(followed[i]) < number)
                target = pool[rand(rng, 1:length(pool))] # a trader, with a chance proportional to 1 + its followers
                if (!(target in followed[i]))
                    push!(followed[i], target)
                    push!(pool, target) # the target has one more follower
                end
            end
        end
        push!(pool, i) # trader i has joined, so later traders can follow it
        joined += 1
    end

    return followed
end

"""
    _followlists(kind::SmallWorldSocialGraph, data::NamedTuple, rng::AbstractRNG) -> Vector{Vector{Int64}}

Build the follow lists of the small-world graph. The traders sit on a ring, and each follows its
`mean_followed` nearest traders, with the nearest `cld(mean_followed, 2)` on the left and the rest on the
right. Each link then moves, with the chance `rewire`, to a trader drawn at random from all traders, drawn
again when the target is the trader itself or is already followed. The time grows in proportion to the
number of links.

### Arguments
- `kind::SmallWorldSocialGraph`: the kind of graph.
- `data::NamedTuple`: the settings, with `number_of_traders`, `mean_followed`, a whole number from `1` to
  `number_of_traders - 1` (for example `4` or `4.0`), and `rewire`.
- `rng::AbstractRNG`: the random number generator.

### Returns
- `Vector{Vector{Int64}}`: entry `i` lists the traders that trader `i` follows.

### Throws
- `ArgumentError`: `mean_followed` is not a whole number from `1` to `number_of_traders - 1`, or `rewire`
  is not a number from `0` to `1` (for example `NaN` or `Inf`).

### Example
```julia
SocialGraphMarkets._followlists(SmallWorldSocialGraph(), (number_of_traders = 100, mean_followed = 4, rewire = 0.1), Xoshiro(1))
```
"""
function _followlists(kind::SmallWorldSocialGraph, data::NamedTuple, rng::AbstractRNG)::Vector{Vector{Int64}}

    # initialize -
    N = data.number_of_traders # the number of traders

    # check the number followed: a whole number from 1 to N - 1; NaN fails too -
    if ((1.0 <= data.mean_followed && data.mean_followed <= N - 1 && isinteger(data.mean_followed)) == false)
        throw(ArgumentError("mean_followed must be a whole number from 1 to number_of_traders - 1 = $(N - 1) on the small-world graph, but it is $(data.mean_followed)"))
    end
    m = Int64(data.mean_followed) # each trader follows its m nearest traders on the ring
    if ((0.0 <= data.rewire && data.rewire <= 1.0) == false) # a chance from 0 to 1; NaN fails too
        throw(ArgumentError("rewire must be between 0 and 1, but it is $(data.rewire)"))
    end
    left = cld(m, 2) # the nearest traders on the left; the extra one is on the left when m is odd
    right = m - left # the nearest traders on the right
    followed = Vector{Vector{Int64}}(undef, N) # trader i => the traders it follows

    # each trader in turn -
    for i in 1:N
        followed[i] = Int64[]

        # the nearest traders on the ring; mod1 wraps the positions around the ring -
        for k in 1:left
            push!(followed[i], mod1(i - k, N))
        end
        for k in 1:right
            push!(followed[i], mod1(i + k, N))
        end

        # move each link, with the chance rewire, to a trader that i is not yet following -
        for k in eachindex(followed[i])
            if (length(followed[i]) < N - 1 && rand(rng) < data.rewire) # a trader that follows every other trader has no link to move
                target = i # redrawn at least once, because a trader never follows itself
                while (target == i || target in followed[i])
                    target = rand(rng, 1:N)
                end
                followed[i][k] = target
            end
        end
    end

    return followed
end

"""
    followercounts(graph::MySocialGraphModel) -> Vector{Int64}

Count the followers of each trader.

### Arguments
- `graph::MySocialGraphModel`: the social graph.

### Returns
- `Vector{Int64}`: entry `j` is the number of traders who follow trader `j`.

### Example
```julia
counts = followercounts(graph);
hub = argmax(counts); # the trader with the most followers
```
"""
function followercounts(graph::MySocialGraphModel)::Vector{Int64}

    # initialize -
    counts = zeros(Int64, length(graph.followed)) # counts[j] is the number of followers of j

    # each link from i to a trader j that i follows adds one follower to j -
    for i in eachindex(graph.followed)
        for j in graph.followed[i]
            counts[j] += 1
        end
    end

    return counts
end

"""
    mostfollowed(graph::MySocialGraphModel, number::Int64; skip::Int64 = 0, seed::Int64 = 1) -> Vector{Int64}

Rank the traders by their number of followers, from most to fewest, and return the traders ranked
`skip + 1` to `skip + number`. With `skip = 0`, the result is the `number` traders with the most followers.
Traders with the same number of followers tie, and the function always breaks a tie at random. The traders
are first put in a random order with a Fisher-Yates shuffle drawn from `Xoshiro(seed)`, the same shuffle
that `_placeorders!(...)` uses, and a stable sort by followers then keeps the traders of a tie in that
random order. The seed changes only the order within a tie, so the number of followers of each rank is the
same for every seed. The same graph, `number`, `skip`, and `seed` give the same traders, and the call
`mostfollowed(graph, number; skip = k, seed = s)` returns the entries `k + 1` to `k + number` of the call
`mostfollowed(graph, number + k; seed = s)`.

Ties matter on the grid and on the small-world graph. On the grid, every trader has 4 followers, and on
the small-world graph with a small `rewire`, most traders have the same few numbers of followers. Ties
broken by trader number would return a block of neighboring seats, and many of the followers of the
block would be members of the block. Ties broken at random spread the group over the graph. The function
`groupfollowers(graph, group)` counts the links into a group and the links that come from traders outside
the group.

### Arguments
- `graph::MySocialGraphModel`: the social graph.
- `number::Int64`: the number of traders to return.
- `skip::Int64`: the number of top-ranked traders to leave out, `0` by default.
- `seed::Int64`: the seed of the generator that breaks the ties at random, `1` by default.

### Returns
- `Vector{Int64}`: the traders ranked `skip + 1` to `skip + number`, in rank order.

### Throws
- `ArgumentError`: `number` or `skip` is negative, or `skip + number` exceeds the number of traders.

### Example
```julia
hubs = mostfollowed(graph, 40);                        # the 40 traders with the most followers
next = mostfollowed(graph, 40; skip = 40);             # the next 40
other = mostfollowed(graph, 40; skip = 40, seed = 2);  # the next 40, with the ties broken by another seed
```
"""
function mostfollowed(graph::MySocialGraphModel, number::Int64; skip::Int64 = 0, seed::Int64 = 1)::Vector{Int64}

    # check the arguments -
    N = length(graph.followed) # the number of traders
    if (number < 0 || skip < 0 || skip + number > N)
        throw(ArgumentError("number and skip must not be negative, and skip + number must not exceed the number of traders"))
    end

    # initialize: the followers of each trader, and the order in which the traders enter the sort -
    counts = followercounts(graph)
    order = collect(1:N) # the traders in trader number order, before the shuffle

    # shuffle the order: for each position k from N down to 2, one uniform draw picks a position j from 1 to k,
    # and the traders at positions j and k swap places -
    rng = Xoshiro(seed) # the generator of the shuffle
    for k in N:-1:2
        j = 1 + floor(Int64, rand(rng) * k) # a position from 1 to k, each with the chance 1 / k
        trader = order[k]
        order[k] = order[j]
        order[j] = trader
    end

    # the followers of the trader at each position of the order -
    ordercounts = zeros(Int64, N)
    for k in 1:N
        ordercounts[k] = counts[order[k]]
    end

    # rank by followers, most first; a stable sort keeps the traders of a tie in their shuffled order -
    positions = sortperm(ordercounts; rev = true, alg = MergeSort)
    ranking = zeros(Int64, N)
    for k in 1:N
        ranking[k] = order[positions[k]]
    end

    return ranking[(skip + 1):(skip + number)]
end

"""
    groupfollowers(graph::MySocialGraphModel, group::AbstractVector{Int64}) -> NamedTuple

Count the links into a group of traders, for example the seats of a panic group. A link runs from a trader
`i` to each trader `j` that trader `i` follows. The total `total` is the number of links from any trader to
a member of the group, which equals the sum of the follower counts of the members. The outside count
`outside` is the number of those links that come from a trader who is not a member of the group. The difference
`total - outside` is the number of links from one member of the group to another. A trader listed twice in
`group` counts once. The function makes one pass over the links of the graph.

### Arguments
- `graph::MySocialGraphModel`: the social graph.
- `group::AbstractVector{Int64}`: the traders of the group, each from `1` to the number of traders, e.g.,
  `[3, 7, 12]`, `1:41`, or the traders that `mostfollowed(...)` returns.

### Returns
- `NamedTuple`: the fields `total`, the number of links from any trader to a member of the group, and
  `outside`, the number of those links that come from a trader outside the group, each an `Int64`.

### Throws
- `ArgumentError`: a trader of `group` is outside `1` to the number of traders.

### Example
```julia
grid = build(MySocialGraphModel, (kind = GridSocialGraph(), number_of_traders = 4096, mean_followed = 4,
    attention = (0.5, 1.0), rewire = 0.1, seed = 1));
groupfollowers(grid, 1:41)                    # (total = 164, outside = 84): the block shares 80 links
groupfollowers(grid, mostfollowed(grid, 41))  # the same total, with more links from outside the group
```
"""
function groupfollowers(graph::MySocialGraphModel, group::AbstractVector{Int64})::NamedTuple

    # check that every trader of the group is a trader of the graph -
    N = length(graph.followed) # the number of traders
    for j in group
        if (j < 1 || j > N)
            throw(ArgumentError("trader $(j) of the group is not in the graph, which has $(N) traders"))
        end
    end

    # mark the members of the group; a trader listed twice is marked once -
    member = falses(N)
    for j in group
        member[j] = true
    end

    # one pass over the links: a link from trader i to a member j counts toward the total, and toward outside
    # when trader i is not a member -
    total = 0 # the links into the group
    outside = 0 # the links into the group from traders outside the group
    for i in 1:N
        for j in graph.followed[i]
            if (member[j] == true)
                total += 1
                if (member[i] == false)
                    outside += 1
                end
            end
        end
    end

    # return the two counts -
    return (total = total, outside = outside)
end
