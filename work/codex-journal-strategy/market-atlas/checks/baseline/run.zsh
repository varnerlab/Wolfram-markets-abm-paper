#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
export JULIA_DEPOT_PATH="$PWD/../depot:$HOME/.julia" TMPDIR="$PWD/../tmp" JULIA_NUM_PRECOMPILE_TASKS=1 JULIA_IMAGE_THREADS=1 OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
exec /usr/bin/caffeinate -i "$HOME/.julia/juliaup/julia-1.13.5+0.aarch64.apple.darwin14/Julia-1.13.app/Contents/Resources/julia/bin/julia" --startup-file=no --project=../../../studies --gcthreads=1 -t 8,0 checks/baseline/run.jl
