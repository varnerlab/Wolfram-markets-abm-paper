# Internals

```@meta
CurrentModule = SocialGraphMarkets
```

The private functions of the package have names that start with an underscore, and the package does not
export them. A script reaches a private function with the package name in front of it, for example
`SocialGraphMarkets._enter!(market, 7, 120)`. This page holds the docstring of every private function, so
that a reader can check each part of a step against the code. The functions are grouped by the file in
`src/` that defines them, in alphabetical order within each file. The files `src/Queues.jl`,
`src/Types.jl`, and `src/Files.jl` define no private function. The section on `src/Rules.jl` holds the
computation of the powers of three that weight the digits of a rule number, `_powersofthree()`, and the
check of the number of bins, `_checkbins(bins)`. The section on `src/Market.jl` holds the five helpers of
the fill rules, `_orderlimit(rule, side, price)`, `_tiesplayer(rule)`, `_cancelpanicbuys!(market, panic)`,
`_drawfills!(market)`, and `_cantrade(rule, market, order, price)`.

## Builders (`src/Factory.jl`)

```@autodocs
Modules = [SocialGraphMarkets]
Pages = ["Factory.jl"]
Public = false
```

## Rules and policies (`src/Rules.jl`)

```@autodocs
Modules = [SocialGraphMarkets]
Pages = ["Rules.jl"]
Public = false
```

## Graphs (`src/Graphs.jl`)

```@autodocs
Modules = [SocialGraphMarkets]
Pages = ["Graphs.jl"]
Public = false
```

## The market step (`src/Market.jl`)

```@autodocs
Modules = [SocialGraphMarkets]
Pages = ["Market.jl"]
Public = false
```

## Simulation and records (`src/Simulate.jl`)

```@autodocs
Modules = [SocialGraphMarkets]
Pages = ["Simulate.jl"]
Public = false
```
