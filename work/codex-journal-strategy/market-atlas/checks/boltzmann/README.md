# Fixed investor policies and the SPY screen

Open [the local viewer](../../BOLTZMANN.html) in the market atlas. Keep the original folders beside it. The viewer reads the reviewed charts in `checks/baseline/panels` and `checks/library/panels` and links to the original minute data.

## Reproduce the calculation

Start in `work/codex-journal-strategy/market-atlas` with Julia 1.13.5 and the existing studies environment. No command below runs a new trading history. The `source` folder contains copies of the earlier scripts used in developing this analysis.

```sh
export JULIA_DEPOT_PATH="$PWD/../depot:$HOME/.julia" TMPDIR="$PWD/../tmp"
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
export JULIA_NUM_PRECOMPILE_TASKS=1 JULIA_IMAGE_THREADS=1
run_policy_archive() {
    julia --startup-file=no --project=../../../studies --gcthreads=1 -t "$1,0" "checks/boltzmann/$2.jl"
}
run_policy_archive 8 founders
run_policy_archive 1 comparisons
run_policy_archive 1 activity
run_policy_archive 1 viewer
```

## Reconstructed policies

[All original starts](all.csv) and [the qualifying subset](qualified.csv) share a seed key with the original indexes. The first calculation reproduces a saved excess kurtosis of 3.500381817185593 for start 11400000451. It then checks every policy entry and listening seat against the original constructor at one start per population, covering all four graphs. Later replacements depend on the history of trading. The founder measurements apply only to the initial draw.

Each policy has 15 instructions. Its alignment A is the sum of each step times half its neighbor signal. For preference J, the original founder distribution assigns a policy energy of −JA and probability exp(JA)/Z, where Z sums the weights of all 14,348,907 policies. Independent draws give a configuration energy equal to the sum over investors. `total_energy` and `log_probability` refer to the complete assignment to labeled seats, conditional on the design. This calculation requires no equilibrium assumption for prices.

The columns starting with `theory_` describe the distribution of one policy. H is Shannon entropy in nats, A is expected alignment and E is expected energy. The columns starting with `mean_` average actual founder scores. The `listener_` columns restrict the averages to founders assigned access to neighbors. The moves statistic counts nonzero instructions. Net sums the signed instructions. The columns `z` and `z_E` standardize the listener means using the theoretical standard deviation of the mean. Energy is constant for the neutral distribution, so its standardized score is undefined.

The empirical entropy `sample_H` uses the observed proportions of complete policies. It depends on the number of investors sampled. The column `restricted_H` counts the entropy available if listeners can consult all cells while everyone else can consult only the three zero-signal cells. It averages this upper bound across seats. The column `zero_profiles` counts the distinct triples of zero-signal instructions among nonlisteners.

## Comparisons and uncertainty

[Selection comparisons](selection.csv) average the difference between passes and misses equally across population and graph combinations. Listener alignment and energy use the theoretical standardization above. Other measures use the sample standard deviation within the combination. For each comparison, 20,000 shuffles preserve the number passing in each combination. The limits are the central 95% of this null distribution. The two-sided probabilities are unadjusted for the multiple exploratory tests. [Individual combinations](cells.csv) and [group means](settings.csv) retain both original collections separately.

[Matched comparisons](matched.csv) use a separate 32 starts at 8,192 investors with 5,792 listening seats. Each start has one neutral, one contrarian and one following market. The strength comparison averages both signs and subtracts neutral. The direction comparison subtracts contrarian from following. The limits are percentile intervals from 20,000 bootstrap samples of complete starts within networks. [Individual differences](by-start.csv) show all 32 triples. The sample excludes the runs that changed how decisions were made on a repeat visit.

[Activity measurements](activity.csv) use the first consultation of a policy cell by an initial investor at a signal of −1 or +1, including warm-up. Each history gets equal weight. [Trade comparisons](trade-effects.csv) divide the measured six sessions into first fills for an investor, fills exactly one second after the investor's previous fill, and all later repeat fills. These are accounting categories. A change in the number of consecutive fills alone cannot establish which mechanism caused it.
