#!/bin/sh
# The native target's speed (milestone 7a): programs built natively
# against the same programs through the C target (w1 build --target=c,
# gcc -O2), w1 built natively (DIR/w1n, made by tests/self_native.sh)
# against w1 built by stage0 + gcc -O2 (build/w1) on the compiler's own
# workloads, and the time to build w1 natively against gcc -O2 on
# bootstrap/w1.c (whose result, w1boot, is measured too).  Best of 3 wall times.
#
#   compiler/tests/native_bench.sh <w1> <w1n>
set -u
W1=$1; WN=$2
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
case $WN in /*) ;; *) WN=$(pwd)/$WN ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-gcc}
B=$HERE/build/nbench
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
echo "== programs: native vs C target (gcc -O2), ms"
for p in "$HERE"/tests/bench/*.w "$HERE"/../stage0/bench/c/*.w "$HERE"/../stage0/bench/ptrsize/*.w; do
    n=$(basename "$p" .w)
    "$W1" build --target=c -o "$B/$n.c" "$p" && $CC -std=c89 -O2 -o "$B/$n.cbin" "$B/$n.c" -lm
    "$W1" build --target=linux-aarch64 -o "$B/$n.nbin" "$p" && chmod +x "$B/$n.nbin"
    if [ "$("$B/$n.cbin" 2>&1)" != "$("$B/$n.nbin" 2>&1)" ]; then echo "$n: OUTPUT DIFFERS"; continue; fi
    echo "$n: native $(best "$B/$n.nbin") ms, C -O2 $(best "$B/$n.cbin") ms"
done
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/../stage0/bench/gen_check.sh" 1000000 > "$C"
lines=$(cat $(find "$HERE/src" -name '*.w') $(find "$HERE/../std" -name '*.w') | wc -l)
tn=$(best "$WN" build --target=linux-aarch64 -o "$B/self.bin" "$HERE/src")
echo "== building w1: w1n native build of src ($lines lines of src and std): $tn ms" \
    "($(( lines * 1000 / (tn + 1) )) lines/s)"
echo "   gcc -O2 on bootstrap/w1.c: $(best $CC -std=c89 -O2 -o "$B/w1boot" "$HERE/../bootstrap/w1.c" -lm) ms"
echo "== w1 workloads, ms: w1n (native), w1boot (bootstrap/w1.c, gcc -O2), $(basename "$W1") ($W1)"
for w in "$WN" "$B/w1boot" "$W1"; do
    echo "$(basename "$w"): check 1M lines $(best "$w" check --lib "$C"), check src $(best "$w" check "$HERE/src")," \
        "build --target=c src $(best "$w" build --target=c -o "$B/self.c" "$HERE/src")," \
        "build --target=linux-aarch64 src $(best "$w" build --target=linux-aarch64 -o "$B/self.bin" "$HERE/src")," \
        "run fib.w $(best "$w" run "$HERE/tests/bench/fib.w"), run loop.w $(best "$w" run "$HERE/tests/bench/loop.w")"
done
