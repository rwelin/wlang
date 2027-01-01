#!/bin/sh
# Lex+parse (and check) throughput of w1 on the synthetic 1M-line file of
# tests/bench/gen.sh (generated once into build/bench_1M.w).  Prints the
# best of 3 runs of each.
#
#   compiler/tests/bench.sh <w1>
set -u
W1=$1
HERE=$(cd "$(dirname "$0")/.." && pwd)
F=$HERE/build/bench_1M.w
[ -f "$F" ] || sh "$HERE/tests/bench/gen.sh" 1000000 > "$F"
best() {   # best wall time in ms of 3 runs of "$@"
    b=
    for i in 1 2 3; do
        s=$(date +%s%N); "$@" > /dev/null 2>&1; e=$(date +%s%N)
        t=$(( (e - s) / 1000000 ))
        if [ -z "$b" ] || [ "$t" -lt "$b" ]; then b=$t; fi
    done
    echo "$b"
}
echo "file: $(wc -l < "$F") lines, $(wc -c < "$F") bytes"
"$W1" parse --stats "$F"
echo "w1 parse (process, best of 3): $(best "$W1" parse "$F") ms"

# Lex+parse+check throughput on the well-typed program of tests/bench/gen_check.sh
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/tests/bench/gen_check.sh" 1000000 > "$C"
echo "check file: $(wc -l < "$C") lines, $(wc -c < "$C") bytes"
"$W1" check --lib --stats "$C"
echo "w1 check (process, best of 3): $(best "$W1" check --lib "$C") ms"
