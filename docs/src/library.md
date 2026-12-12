# Library

```@meta
CurrentModule = SocialGraphMarkets
```

This page holds the docstring of every exported type and function of the package, grouped by the
file in `src/` that defines it. The [Internals](internals.md) page holds the docstrings of the private
functions.

```@index
Pages = ["library.md"]
```

## Types (`src/Queues.jl` and `src/Types.jl`)

The queue type `MyQueue` and its five functions come from `src/Queues.jl`. Every other type comes from
`src/Types.jl`.

```@docs
MyQueue
Base.push!(::MyQueue, ::Any)
Base.popfirst!(::MyQueue)
Base.peek(::MyQueue)
Base.isempty(::MyQueue)
Base.length(::MyQueue)
MyTraderPolicyModel
MyEntryMixModel
AbstractSocialGraphKind
GridSocialGraph
RandomSocialGraph
PreferentialSocialGraph
SmallWorldSocialGraph
MySocialGraphModel
MyOrderModel
MyDealerModel
AbstractExitRule
NoExit
ExitWhenEmpty
RandomTurnover
AbstractBinRounding
RoundHalfTowardZero
RoundHalfDown
RoundHalfAwayFromZero
AbstractReading
ReadIntentions
ReadColors
AbstractFillRule
FillAtAnyPrice
LimitPriceFill
ChanceFill
MySocialMarketModel
```

## Builders (`src/Factory.jl`)

```@docs
build
```

## Rules and policies (`src/Rules.jl`)

```@docs
rulesignals
rulenumber
rulesignal
ruletraits
MyTraderPolicyModel(::Int64, ::Int64)
policytraits
drawrule
drawpolicy
```

## Graphs (`src/Graphs.jl`)

```@docs
followercounts
mostfollowed
groupfollowers
```

## The market step (`src/Market.jl`)

```@docs
dealerprice
neighborhoodbin
step!
```

## Simulation and records (`src/Simulate.jl`)

```@docs
simulate
setentrymix!
setstartingbudget!
binshares
traderpolicy
```

## Files (`src/Files.jl`)

```@docs
saverun
loadrun
savegraph
loadgraph
```
