# Rebuild the 400-market collection

The [portable data guide](../../Markets-400/README.md) describes the files, policy measurements and SPY checks. These scripts use the original minute files and the archived SPY targets in the market atlas. After [setup](../../../README.md), run `julia --startup-file=no run.jl rebuild` from `work/codex-journal-strategy/market-atlas` for an isolated reproduction. The individual commands below write directly to the working tree. Use a separate checkout for them.

## Generate and inspect

The optional Zsh command `zsh checks/balanced/run.zsh` resumes the supplemental generator from saved batches. The script uses eight Julia workers and starts by checking the previous validation result of five passes in 32 histories. It verifies each saved batch plan before reusing the results. An incomplete batch resumes from the same seeds. The baseline and earlier exploratory files stay separate. The `source` folder includes the policy distribution calculation and the original index of qualifying markets. The code loads the atlas simulation through `size-audit.jl`.

Each batch has eight starts at one population. For each slot, choose the network with the largest remaining deficit divided by one plus its number of slots already allocated in that batch. Break ties in the order small-world, grid, preferential attachment, random. Update the deficits after the entire batch. Within each population and network, keep the first qualifying starts in assignment order up to the target of 25, including the archived selections.

```sh
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 JULIA_NUM_PRECOMPILE_TASKS=1 JULIA_IMAGE_THREADS=1
run_market_check() {
    julia --startup-file=no --project=. --gcthreads=1 -t "$1,0" "checks/balanced/$2.jl" "${@:3}"
}
run_market_check 1 checkpoint
```

The checkpoint script recomputes all seven decisions for each selected supplement. It lists the starts still awaiting visual inspection in `pending.csv` and prints the number of current sheets in `review`. Older sheets may remain after a smaller batch. Review each new overview and its six expanded sessions for irregular price movement, quiet periods, flat paths or repeating ramps. After review, pass the ordered seed numbers as additional arguments to the checkpoint command. The script records the verified seed and price digest in `visual-log.csv`. A completed review has 56 entries and no pending starts.

## Assemble and verify

After generation ends, run the following commands in the same shell. Assembly also writes a complete set of supplemental review sheets in `review`. The policy script requires those 56 price digests to match the visual log in order.

```sh
run_market_check 1 assemble
run_market_check 8 policies
run_market_check 1 library-reader
run_market_check 1 verify
run_market_check 1 test-read
```

Assembly checks all supplemental attempts against their original price files and rechecks the 344 selected archival records. The policy script replays the batch schedule and reconstructs the initial policies for every selected market. The reader embeds two plots per market. Verification recalculates all seven checks from each exported minute file, checks the price coordinates in both plots and compares each population index and summary with the combined data. The last command tests the Julia example in the portable guide.
