#!/bin/sh
# Pointer-size benchmark: bench/ptrsize/run.sh <w-binary> [runs]
#
# Builds binary_trees.w, linked_list.w, tree_map.w and graph.w with the C target
# (gcc -O2) and ptr.c with REP=1 (16-byte references), REP=2 (8-byte,
# power-of-two classes), REP=5 (8-byte, 16-byte-granular classes), REP=3
# (raw C, malloc) and REP=4 (raw C, free lists), checks that all print the same result and prints the best
# wall time and peak RSS of each (see docs/design.md, open question on the
# checked reference size).
set -e
w=${1:-build/w}
runs=${2:-3}
case $w in /*) ;; *) w=$(pwd)/$w ;; esac
dir=$(dirname "$w")
here=$(cd "$(dirname "$0")" && pwd)
CC=${CC:-gcc}
m=$dir/measure
[ -x "$m" ] || $CC -std=c89 -O2 -o "$m" "$here/../measure.c"
out=$dir/bench_ptrsize
mkdir -p "$out"
for r in 1 2 5 3 4; do $CC -std=c89 -O2 -DREP=$r -o "$out/ptr$r" "$here/ptr.c"; done
printf '%-13s %17s %17s %17s %17s %17s %17s\n' "" "W via C" "C 16-byte ref" "C 8-byte pow2" "C 8-byte div" "C raw malloc" "C raw freelist"
printf '%-13s %17s %17s %17s %17s %17s %17s\n' benchmark "s / KiB" "s / KiB" "s / KiB" "s / KiB" "s / KiB" "s / KiB"
for p in binary_trees linked_list tree_map graph; do
    "$w" build --target=c -o "$out/$p.c" "$here/$p.w"
    $CC -std=c89 -O2 -o "$out/$p" "$out/$p.c" -lm
    want=$("$out/$p")
    for r in 1 2 5 3 4; do
        got=$("$out/ptr$r" $p)
        [ "$got" = "$want" ] || { echo "ptrsize: $p REP=$r printed '$got', W printed '$want'" >&2; exit 1; }
    done
    set -- $("$m" "$runs" "$out/$p"); line=$(printf '%8s %8s' "$1" "$2")
    for r in 1 2 5 3 4; do
        set -- $("$m" "$runs" "$out/ptr$r" $p); line="$line $(printf '%8s %8s' "$1" "$2")"
    done
    printf '%-13s %s\n' "$p" "$line"
done
