#!/bin/sh
# The speed of the code w1 generates and of w1 itself.  Programs:
# tests/bench/*.w through the C target (w1 build --target=c, gcc -O2) and,
# on an aarch64 Linux host, natively.  w1: the compiler's own workloads
# on W1 and, given W1N (w1 built natively, DIR/w1n from
# tests/self_native.sh), on W1N and on w1boot (gcc -O2 on bootstrap/w1.c),
# with the time to build w1 natively against gcc -O2.  Best of 3 wall
# times.
#
#   compiler/tests/native_bench.sh <w1> [<w1n>]
set -u
W1=$1; WN=${2:-}
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
case $WN in /*|'') ;; *) WN=$(pwd)/$WN ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "$HERE/../tools/lib.sh"
B=$HERE/build/nbench
mkdir -p "$B"
W_STD=$HERE/../std; export W_STD
NATIVE=
native_host "the native columns" && NATIVE=1
echo "== programs, ms"
for p in "$HERE"/tests/bench/*.w; do
    n=$(basename "$p" .w)
    "$W1" build --target=c -o "$B/$n.c" "$p" && $CC -std=c89 -O2 -o "$B/$n.cbin" "$B/$n.c" -lm
    if [ -z "$NATIVE" ]; then
        echo "$n: C -O2 $(best "$B/$n.cbin") ms"
        continue
    fi
    "$W1" build --target=linux-aarch64 -o "$B/$n.nbin" "$p"
    if [ "$("$B/$n.cbin" 2>&1)" != "$("$B/$n.nbin" 2>&1)" ]; then echo "$n: OUTPUT DIFFERS"; continue; fi
    echo "$n: native $(best "$B/$n.nbin") ms, C -O2 $(best "$B/$n.cbin") ms"
done
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/tests/bench/gen_check.sh" 1000000 > "$C"
W1S=$W1
if [ -n "$WN" ]; then
    lines=$(cat $(find "$HERE/src" -name '*.w') $(find "$HERE/../std" -name '*.w') | wc -l)
    tn=$(best "$WN" build --target=linux-aarch64 -o "$B/self.bin" "$HERE/src")
    echo "== building w1: w1n native build of src ($lines lines of src and std): $tn ms" \
        "($(( lines * 1000 / (tn + 1) )) lines/s)"
    echo "   gcc -O2 on bootstrap/w1.c: $(best $CC -std=c89 -O2 -o "$B/w1boot" "$HERE/../bootstrap/w1.c" -lm) ms"
    echo "== w1 workloads, ms: w1n (native), w1boot (bootstrap/w1.c, gcc -O2), $(basename "$W1") ($W1)"
    W1S="$WN $B/w1boot $W1"
else
    echo "== w1 workloads, ms: $W1"
fi
for w in $W1S; do
    echo "$(basename "$w"): check 1M lines $(best "$w" check --lib "$C"), check src $(best "$w" check "$HERE/src")," \
        "build --target=c src $(best "$w" build --target=c -o "$B/self.c" "$HERE/src")," \
        "build --target=linux-aarch64 src $(best "$w" build --target=linux-aarch64 -o "$B/self.bin" "$HERE/src")," \
        "run fib.w $(best "$w" run "$HERE/tests/bench/fib.w"), run loop.w $(best "$w" run "$HERE/tests/bench/loop.w")"
done
