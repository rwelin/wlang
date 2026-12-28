#!/bin/sh
# Language-level test corpus runner (independent of the compiler's internals).
#
#   tests/run.sh <w-binary> [name...]
#
# For every tests/run/NAME.w (or the given names) it runs, from tests/run,
#   <w-binary> CMD NAME.w ARGS...
# where CMD is the first line of NAME.args (default "run"; e.g. "test" or
# "run --release") and ARGS its second line (default none), and compares
#   stdout       with NAME.stdout  (default: empty)
#   stderr       with NAME.stderr  (default: empty)
#   exit status  with NAME.code    (default: 0)
# A trap exits with status 134 and prints its report on stderr.
# Set UPDATE=1 to rewrite the expected files from the actual results.
set -u
W=$1
shift
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
cd "$(dirname "$0")/run" || exit 2
TMP=${TMPDIR:-/tmp}/wrun.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT
if [ $# -gt 0 ]; then names="$*"; else names=$(ls *.w | sed 's/\.w$//'); fi
pass=0
fail=0
for n in $names; do
    cmd=run
    args=
    if [ -f "$n.args" ]; then
        cmd=$(sed -n 1p "$n.args")
        args=$(sed -n 2p "$n.args")
    fi
    # shellcheck disable=SC2086
    "$W" $cmd "$n.w" $args < /dev/null > "$TMP/out" 2> "$TMP/err"
    code=$?
    if [ "${UPDATE:-}" = 1 ]; then
        if [ -s "$TMP/out" ]; then cp "$TMP/out" "$n.stdout"; else rm -f "$n.stdout"; fi
        if [ -s "$TMP/err" ]; then cp "$TMP/err" "$n.stderr"; else rm -f "$n.stderr"; fi
        if [ "$code" != 0 ]; then echo "$code" > "$n.code"; else rm -f "$n.code"; fi
        continue
    fi
    ok=1
    if [ -f "$n.stdout" ]; then cmp -s "$TMP/out" "$n.stdout" || ok=0; else [ -s "$TMP/out" ] && ok=0; fi
    if [ -f "$n.stderr" ]; then cmp -s "$TMP/err" "$n.stderr" || ok=0; else [ -s "$TMP/err" ] && ok=0; fi
    want=0
    [ -f "$n.code" ] && want=$(cat "$n.code")
    [ "$code" = "$want" ] || ok=0
    if [ $ok = 1 ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $n (exit $code, want $want)"
        if [ -f "$n.stdout" ]; then diff "$n.stdout" "$TMP/out" | head -20; else head -20 "$TMP/out"; fi
        if [ -f "$n.stderr" ]; then diff "$n.stderr" "$TMP/err" | head -20; else head -20 "$TMP/err"; fi
    fi
done
[ "${UPDATE:-}" = 1 ] && exit 0
echo "run tests: $pass passed, $fail failed"
[ $fail = 0 ]
