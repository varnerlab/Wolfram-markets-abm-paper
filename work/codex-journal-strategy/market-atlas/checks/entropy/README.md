# Reproducing the policy experiment

Open [the offline report](../../POLICY-ENTROPY.html) for the results. The slider selects among 61 exact founder distributions. Only the three indicated social preferences were simulated. The intermediate redraw probabilities in section 4 describe one isolated investor.

Run the following commands in `work/codex-journal-strategy/market-atlas` using Julia 1.13.5 and the existing studies environment. The command sequence reuses recorded histories. The reference and replay checks still run. The two market scripts may each take several minutes without cached histories because they preserve all 197,800 one-second updates per market.

```sh
export JULIA_DEPOT_PATH="$PWD/../depot:$HOME/.julia" TMPDIR="$PWD/../tmp"
export JULIA_NUM_PRECOMPILE_TASKS=1 JULIA_IMAGE_THREADS=1
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
run_policy_experiment() {
    julia --startup-file=no --project=../../../studies --gcthreads=1 -t "$1,0" "checks/entropy/$2.jl"
}
run_policy_experiment 1 reference
run_policy_experiment 1 ensemble
run_policy_experiment 1 fixed-signal
run_policy_experiment 1 memory-law
run_policy_experiment 8 pilot
run_policy_experiment 1 analysis
run_policy_experiment 8 memory/pilot
run_policy_experiment 1 memory/analysis
run_policy_experiment 1 report
run_policy_experiment 1 audit
```

## Reading the data

The [main plan](plan.csv) lists eight no-access controls and 96 histories with listening seats. The [memory plan](memory/plan.csv) adds 32 histories using the first 16 main starts with both policy directions. Each plan has its own `attempts.csv` and `paths` directory. The `social` column records the coefficient used to draw the underlying policy. Use `effective_J` for the preference after the optional reversal of the signal columns. A neutral policy has zero social preference.

The files ending in `-decisions.csv` count only genuine policy decisions with a nonzero neighbor signal. The field `h` is the news bias at entry. The two values of `visit` distinguish first use (1) and repeat use (2) for an investor’s private state and signal. The values of `period` distinguish warm-up (1) and measurement (2). In the redrawn histories a repeat still counts as a repeat of the situation. It can generate a different step.

The main [effects](effects.csv) subtract contrarian from following at each start. The [memory effects](memory/effects.csv) subtract fixed from redrawn. The average combines the two signs within a start. The difference row compares the following-minus-contrarian contrast across memory settings. The [lag table](memory/curves.csv) uses the same paired starts throughout. Both analyses keep histories that fail the SPY tests.

The reference checks reproduced 5 passes in 32 archived histories and two full 512-investor paths. The follow-up replayed both directions of one 8,192-investor start with redrawing disabled. Every recorded minute and every decision count matched. The [failure counts](failures.csv) and [follow-up counts](memory/failures.csv) keep the seven tests separate. Multiple misses can belong to one market.

The original scripts for each extension are in the respective `source` directories. The copies used here still read the existing market engine, environment and SPY targets in the atlas. For a fresh simulation, use a separate working copy with empty experiment path directories and the same reference inputs.
