# =============================================================================
# SocialGraphMarkets.jl: the module file
# =============================================================================
# This is the top file of the package. Julia runs it when a script writes
# `using SocialGraphMarkets`. The file does three things, in order:
#
#   1. It loads the external Julia packages that the code uses (`using`).
#   2. It reads in the package code, one file per topic (`include`).
#   3. It lists the names that a script can use directly (`export`).
#
# A name that is not exported can still be reached with the package name in
# front of it, e.g., SocialGraphMarkets._enter!(...).
# =============================================================================
module SocialGraphMarkets # everything up to the matching `end` belongs to this package

# load external packages -
# the line `using PackageName` loads a package and makes its exported names available in this file -
using Random # seeded random numbers (Xoshiro), rand, and shuffle for the runs
using DataFrames # the DataFrame table type for run records
using CSV # reads and writes comma-separated (.csv) files of run records
using JLD2 # reads and writes .jld2 files, a Julia data format for snapshots

# load my codes - order matters: a file that defines a type comes before the files that use it -
include("Queues.jl"); # MyQueue, the first-in-first-out queue of orders
include("Types.jl"); # the policy, entry-mix, social-graph, order, dealer, and market types, the tag types, and the fill rules
include("Factory.jl"); # the build(...) methods; they use rulesignal, _checkbins, and _rulepowers (Rules.jl) and _enter! (Market.jl) only when they run
include("Rules.jl"); # rule numbers, the callable policy, policytraits, drawrule, and drawpolicy
include("Graphs.jl"); # the four social-graph kinds, followercounts, mostfollowed, and groupfollowers
include("Market.jl"); # dealerprice, the entry of a new player, the bin, the intentions, the orders and the fill rules, leaving, and step!
include("Simulate.jl"); # simulate and its records, setentrymix!, setstartingbudget!, binshares, and traderpolicy; it calls step! from Market.jl
include("Files.jl"); # saverun, loadrun, savegraph, and loadgraph

# export the public names -
export MyQueue; # a first-in-first-out queue that holds items of type T
export rulesignals; # the signals of a base rule, from its rule number, the number of bins, and the largest step
export rulenumber; # the rule number of a vector of signals, for a largest step
export rulesignal; # one signal of a base rule, read from one digit of its rule number in base 2 ⋅ maxstep + 1
export ruletraits; # the mean signal, signal slope, Hold share, and resting signal of a base rule, for a largest step
export MyTraderPolicyModel; # the policy of a trader: one base rule for each middle color
export MyEntryMixModel; # the distribution from which a new trader draws its base rules
export build; # builds a model from a type and a NamedTuple of settings
export policytraits; # the mean rule traits over the base rules of a policy
export drawrule; # draws one base rule from an entry mix
export drawpolicy; # draws a policy from an entry mix
export AbstractSocialGraphKind; # the family of social-graph kinds
export GridSocialGraph; # tag: a wrapped square grid, each trader follows its 4 nearest neighbors
export RandomSocialGraph; # tag: each trader follows random traders
export PreferentialSocialGraph; # tag: new traders follow traders who already have many followers
export SmallWorldSocialGraph; # tag: a ring of nearest traders with some links moved at random
export MySocialGraphModel; # whom each trader follows, and its attention weights
export followercounts; # the number of followers of each trader
export mostfollowed; # the traders ranked by followers, from most to fewest
export groupfollowers; # the links into a group of traders, and the links from outside the group
export MyOrderModel; # one order in the buy queue or the sell queue, with its limit price
export MyDealerModel; # the constant-product dealer that fills orders and sets the price
export dealerprice; # the price of the dealer, its cash divided by its shares
export AbstractExitRule; # the family of exit rules
export NoExit; # tag: a closed market, where no player leaves
export ExitWhenEmpty; # tag: a player leaves when it has no shares, or too little cash to buy one
export RandomTurnover; # the player in each seat leaves with a fixed chance in each step
export AbstractBinRounding; # the family of bin roundings
export RoundHalfTowardZero; # tag: the bin rounds a half toward bin 0
export RoundHalfDown; # tag: the bin rounds a half down, toward Sell
export RoundHalfAwayFromZero; # tag: the bin rounds a half away from bin 0
export AbstractReading; # the family of readings: what a social trader reads from the traders it follows
export ReadIntentions; # tag: a social trader reads the intentions of the traders it follows
export ReadColors; # tag: a social trader reads the colors of the traders it follows
export AbstractFillRule; # the family of fill rules: when an order in a queue can trade
export FillAtAnyPrice; # tag: every order can trade at any price
export LimitPriceFill; # an order trades only inside its limit price, set by a tolerance, and its player waits with it
export ChanceFill; # an order in a queue can trade with a fixed chance in each step, and its player waits with it
export MySocialMarketModel; # the market: the graph, the dealer, the queues, and the player in each seat
export neighborhoodbin; # the bin, from -B to B, of a social player, from the values it sees
export step!; # runs one step of the market: intentions, orders, fills, then leaving and entering
export simulate; # runs many steps, and records each step, the colors, snapshots, and the players who leave
export setentrymix!; # replaces the entry mix, from which the new players draw
export setstartingbudget!; # replaces the cash and the shares with which a new player starts
export binshares; # the share of the social players at each bin, when each looks at every trader it follows, under the reading of the market
export traderpolicy; # the policy of the player in a seat, built from the rules of the market
export saverun; # writes a run into a folder: record.csv, leavers.csv, and snapshots.jld2
export loadrun; # reads a run back from its folder
export savegraph; # writes a social graph into one .jld2 file
export loadgraph; # reads a social graph back

end # module
