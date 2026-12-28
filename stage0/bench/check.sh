#!/bin/sh
# Performance regression check: bench/check.sh <w-binary>
#
# Runs the lex+parse+check benchmark (bench/run_check.sh, about 1M lines)
# three times and fails if the best "total" time exceeds the threshold.
#
# The threshold is BENCH_CHECK_MAX seconds (default below): about 30% above
# the time measured on the reference machine (Raspberry Pi 5, gcc 14, -O2,
# idle machine), see stage0/README.md. To recalibrate after an intended
# change, or on another machine: run `make bench-check` a few times on an
# idle machine, take the best total, multiply by 1.3 and update DEFAULT_MAX
# (or set BENCH_CHECK_MAX in the environment).
set -e
DEFAULT_MAX=1.02    # measured best: 0.78 s (2026-12-28)
w=${1:-build/w}
max=${BENCH_CHECK_MAX:-$DEFAULT_MAX}
best=
for i in 1 2 3; do
    t=$(sh "$(dirname "$0")/run_check.sh" "$w" | awk '$1 == "total" { print $2 }')
    [ -n "$t" ] || { echo "bench-check: no total time in the benchmark output" >&2; exit 1; }
    if [ -z "$best" ] || awk -v a="$t" -v b="$best" 'BEGIN { exit !(a < b) }'; then best=$t; fi
done
if awk -v a="$best" -v m="$max" 'BEGIN { exit !(a > m) }'; then
    echo "bench-check: FAIL: lex+parse+check took ${best} s, threshold ${max} s"
    exit 1
fi
echo "bench-check: lex+parse+check ${best} s (threshold ${max} s)"
