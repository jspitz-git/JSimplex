#!/usr/bin/env bash
set -euo pipefail
s=$(dirname "$0")
for mode in plain audit work; do
    audit=0
    workmode=0
    if [[ $mode == audit ]]; then audit=1; fi
    if [[ $mode == work ]]; then workmode=1; fi
    FT_ADAPT_AUDIT=$audit FT_ADAPT_WORK=$workmode taskset -c 5 julia --startup-file=no --compiled-modules=existing --check-bounds=yes -O1 -g0 --project=diagnostics/ft-ftran-history-integrated/snapshot "$s/fixtures.jl" > "$s/results/fixture-$mode.log" 2>&1
    tail -4 "$s/results/fixture-$mode.log"
done
