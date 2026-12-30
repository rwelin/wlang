#!/bin/sh
# The C target's code: tests/bench/*.w built with w1 and with stage0 (gcc
# -O2), and w1 built from its own C (build/w1) against w1 built by stage0
# (build/w1-stage0) on the compiler's own workloads.  Best of 3 wall times.
#
#   compiler/tests/c_bench.sh <w1> <w1 built by stage0> <stage0 w>
set -u
W1=$1; W2=$2; W0=$3
HERE=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-gcc}
B=$HERE/build/cbench
mkdir -p "$B"
W_STD=$HERE/../std; export W_STD
best() {
    b=
    for i in 1 2 3; do
        s=$(date +%s%N); "$@" > /dev/null 2>&1; e=$(date +%s%N)
        t=$(( (e - s) / 1000000 ))
        if [ -z "$b" ] || [ "$t" -lt "$b" ]; then b=$t; fi
    done
    echo "$b"
}
for p in "$HERE"/tests/bench/*.w; do
    n=$(basename "$p" .w)
    "$W1" build --target=c -o "$B/$n.w1.c" "$p" && $CC -std=c89 -O2 -o "$B/$n.w1" "$B/$n.w1.c" -lm
    "$W0" build --target=c -o "$B/$n.s0.c" "$p" && $CC -std=c89 -O2 -o "$B/$n.s0" "$B/$n.s0.c" -lm
    echo "$n.w: w1's C $(best "$B/$n.w1") ms, stage0's C $(best "$B/$n.s0") ms"
done
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/../stage0/bench/gen_check.sh" 1000000 > "$C"
for w in "$W1" "$W2"; do
    echo "$w: check 1M lines $(best "$w" check "$C") ms, check src $(best "$w" check "$HERE/src") ms," \
        "build --target=c src $(best "$w" build --target=c -o "$B/self.c" "$HERE/src") ms," \
        "run fib.w $(best "$w" run "$HERE/tests/bench/fib.w") ms"
done
