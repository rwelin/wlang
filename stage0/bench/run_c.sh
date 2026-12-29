#!/bin/sh
# Interpreter vs C target: bench/run_c.sh <w-binary> [runs]
#
# For each program in bench/c/: the best wall time and peak RSS of `w run`
# (the interpreter) and of the executable built by `w build --target=c`
# and $CC -O2 (default gcc), native and emulated 64-bit integers; then the
# code generation speed on the 1M-line benchmark (gen_check.sh, every
# function of the root module translated: w build --target=c --lib).
set -e
w=${1:-build/w}
runs=${2:-3}
case $w in /*) ;; *) w=$(pwd)/$w ;; esac
dir=$(dirname "$w")
here=$(cd "$(dirname "$0")" && pwd)
CC=${CC:-gcc}
m=$dir/measure
[ -x "$m" ] || $CC -std=c89 -O2 -o "$m" "$here/measure.c"
out=$dir/bench_c
mkdir -p "$out"
printf '%-10s %18s %18s %18s %9s\n' program "interp s / KiB" "C -O2 s / KiB" "C emul64 s / KiB" speedup
for p in fib sieve strings maps tables; do
    "$w" build --target=c -o "$out/$p.c" "$here/c/$p.w"
    $CC -std=c89 -O2 -o "$out/$p" "$out/$p.c" -lm
    $CC -std=c89 -O2 -DW_EMULATE_I64 -o "$out/$p-emul" "$out/$p.c" -lm
    set -- $("$m" "$runs" "$w" run "$here/c/$p.w"); ti=$1; ri=$2
    set -- $("$m" "$runs" "$out/$p"); tc=$1; rc=$2
    set -- $("$m" "$runs" "$out/$p-emul"); te=$1; re=$2
    printf '%-10s %9s %8s %9s %8s %9s %8s %8sx\n' "$p" "$ti" "$ri" "$tc" "$rc" "$te" "$re" \
        "$(awk -v a="$ti" -v b="$tc" 'BEGIN { printf "%.0f", (b > 0) ? a / b : 0 }')"
done
lines=1000000
big=$dir/bench_check_$lines.w
[ -f "$big" ] || sh "$here/gen_check.sh" "$lines" > "$big"
n=$(wc -l < "$big")
set -- $("$m" 1 "$w" check --lib "$big"); tchk=$1
set -- $("$m" 1 "$w" build --target=c --lib -o "$out/big.c" "$big"); tb=$1; rb=$2
sz=$(wc -c < "$out/big.c"); cl=$(wc -l < "$out/big.c")
echo "codegen: $n W lines: check ${tchk} s; check + C generation ${tb} s ($(awk -v n="$n" -v t="$tb" 'BEGIN { printf "%.0f", n / t }') lines/s, peak ${rb} KiB)"
echo "         output $sz bytes, $cl C lines ($(awk -v a="$cl" -v n="$n" 'BEGIN { printf "%.1f", a / n }') C lines per W line)"
rm -f "$out/big.c"
