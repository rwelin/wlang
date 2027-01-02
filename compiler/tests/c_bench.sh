#!/bin/sh
# The C target's code: tests/bench/*.w built with w1 (gcc -O2), and w1
# itself (build/w1, built from its own C) on the compiler's own workloads.
# Best of 3 wall times.
#
#   compiler/tests/c_bench.sh <w1>
set -u
W1=$1
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "$HERE/../tools/lib.sh"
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
    "$W1" build --target=c -o "$B/$n.c" "$p" && $CC -std=c89 -O2 -o "$B/$n" "$B/$n.c" -lm
    echo "$n.w: $(best "$B/$n") ms"
done
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/tests/bench/gen_check.sh" 1000000 > "$C"
echo "$W1: check 1M lines $(best "$W1" check --lib "$C") ms, check src $(best "$W1" check "$HERE/src") ms," \
    "build --target=c src $(best "$W1" build --target=c -o "$B/self.c" "$HERE/src") ms," \
    "run fib.w $(best "$W1" run "$HERE/tests/bench/fib.w") ms"
