#!/bin/sh
# Lex+parse throughput of w1 against stage0 on the synthetic 1M-line file
# of stage0/bench/gen.sh (generated once into build/bench_1M.w).  Prints the
# best of 3 runs of each.
#
#   compiler/tests/bench.sh <w1> <stage0 w>
set -u
W1=$1; W0=$2
HERE=$(cd "$(dirname "$0")/.." && pwd)
F=$HERE/build/bench_1M.w
[ -f "$F" ] || sh "$HERE/../stage0/bench/gen.sh" 1000000 > "$F"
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
t1=$(best "$W1" parse "$F")
t0=$(best "$W0" parse "$F")
echo "w1 parse (process, best of 3):     $t1 ms"
echo "stage0 parse (process, best of 3): $t0 ms"
