#!/bin/sh
# Interpreter throughput: w1 run --stats (IR instructions per second) and
# the process time of w1 (best of 3) on the programs of tests/bench/.
#
#   compiler/tests/interp_bench.sh <w1>
set -u
W1=$1
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../tools/lib.sh"
for p in "$HERE"/bench/*.w; do
    echo "$(basename "$p"): $("$W1" run --stats "$p" 2>&1 >/dev/null | grep '^interp:')"
    echo "  process: $(best "$W1" run "$p") ms"
done
