#!/bin/sh
# Lex+parse (and check) throughput of w1 against stage0 on the synthetic 1M-line file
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

# Lex+parse+check throughput on the well-typed program of stage0/bench/gen_check.sh
C=$HERE/build/bench_check_1M.w
[ -f "$C" ] || sh "$HERE/../stage0/bench/gen_check.sh" 1000000 > "$C"
echo "check file: $(wc -l < "$C") lines, $(wc -c < "$C") bytes"
"$W1" check --lib --stats "$C"
"$W0" check --lib --stats "$C"
c1=$(best "$W1" check --lib "$C")
c0=$(best "$W0" check --lib "$C")
echo "w1 check (process, best of 3):     $c1 ms"
echo "stage0 check (process, best of 3): $c0 ms"
