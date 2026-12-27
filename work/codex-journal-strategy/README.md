# Run the 400-market study on another computer

To browse the data, open [Library.html](market-atlas/Markets-400/Library.html) in a browser after checking out the repository. The self-contained charts work offline without Julia. Keep [the complete folder](market-atlas/Markets-400) together to access the minute files. The [data guide](market-atlas/Markets-400/README.md) explains the seven SPY checks, growth rate units, policy measurements and selection procedure.

To run the simulations, clone the whole repository. The atlas uses the market model in [src](../../src), the two-exchange simulator in [studies](../../studies) and the original versioned settings. The repository includes the 400 histories, all 3,320 attempt records, the three selection sources, the SPY reference statistics and the Julia code. The machine that generated the data can be offline.

## First run

Install 64-bit Julia 1.13.5. If you use Juliaup, install that version with `juliaup add 1.13.5` and use `julia +1.13.5` in place of `julia` below. Use a computer with Git and access to this repository.

```sh
git clone --config core.autocrlf=false https://github.com/varnerlab/Wolfram-markets-abm-paper.git
cd Wolfram-markets-abm-paper/work/codex-journal-strategy/market-atlas
julia --startup-file=no run.jl setup
```

Setup downloads the packages pinned in [Manifest.toml](market-atlas/Manifest.toml) and checks that Julia loads the market simulator from this checkout. It verifies the 417 file checksums, independently recomputes all seven tests for each market, checks 800 plots against the recorded closes and runs the data guide’s example. The first run can take several minutes while Julia compiles the packages. The scripts run on the CPU and require no GPU, language model, API key or separate SPY download.

## Choose a calculation

Run these commands from `work/codex-journal-strategy/market-atlas` after setup.

| Command | What it checks |
|---|---|
| `julia --startup-file=no run.jl verify` | Repeat the full collection check offline. |
| `julia --startup-file=no run.jl replay 10350000374` | Generate one complete market from its seed, including the warm-up, and compare all 26 original minute columns with the saved six sessions. Substitute any seed in [markets.csv](market-atlas/Markets-400/markets.csv). |
| `julia --startup-file=no run.jl microstate` | Reproduce the four matched restarts, compare investor placement and dealer liquidity, and check both [microstate tables](market-atlas/checks/microstate). |
| `julia --startup-file=no run.jl boltzmann` | Reconstruct initial policies for the 2,912 starts before the supplement and reproduce the nine [policy analysis tables](market-atlas/checks/boltzmann). |
| `julia --startup-file=no run.jl rebuild` | Assemble all 400 markets from the saved source histories, recover their initial policy measurements, regenerate the viewer and compare the exported tables with the archive. |

The [launcher](market-atlas/run.jl) runs each calculation in a separate Julia process and uses up to four simulation workers. The microstate, Boltzmann and rebuild commands write to temporary folders and remove them on completion. The archived results remain available for inspection. For a complete simulation from a seed, use `replay`. The rebuild command reuses saved histories, including the 408 supplemental attempts.

These checks intentionally flag any mismatch. For a checksum failure, check the Git line endings and the file named in the error. For a simulation mismatch, check the Julia version and use an unmodified checkout. Results that depend on floating-point operations can diverge across processors.

## Scientific context

Each population has 25 markets for each of four network types. These markets were selected for their one-minute growth rate statistics. For estimating how often a market qualifies, use the 2,048 fixed [baseline attempts](market-atlas/Baseline-Markets/attempts.csv). The supplemental runs targeted the remaining gaps.

Start with [What is a market microstate?](market-atlas/MICROSTATE.md) for the paired restart experiments. The [Boltzmann notes](market-atlas/checks/boltzmann/README.md) describe the policy distribution and the [selection notes](market-atlas/checks/balanced/README.md) explain how the 400 markets were assembled.
