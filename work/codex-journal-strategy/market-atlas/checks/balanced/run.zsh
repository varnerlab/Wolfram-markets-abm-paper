#!/bin/zsh
set -eu
cd "${0:A:h}/../.."

# Keep the archived Julia version under Juliaup, or use a standalone 1.13.5 installation on PATH.
export JULIAUP_CHANNEL=1.13.5 OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
export JULIA_NUM_PRECOMPILE_TASKS=1 JULIA_IMAGE_THREADS=1
runner=(julia --startup-file=no --project=. --gcthreads=1 -t 8,0 checks/balanced/run.jl)

# Keep macOS awake for long batches when the system utility is available.
if [[ "$OSTYPE" == darwin* ]] && command -v caffeinate >/dev/null; then
    exec caffeinate -i "${runner[@]}"
fi
exec "${runner[@]}"
