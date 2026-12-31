#!/bin/sh
# Instrumentation output check (spec 23.6): for each program, runs
#   w run|test --instrument=zones --trace-out=T --profile-summary=S
# validates the trace with trace_check and requires the summary implied by
# the trace to equal the --profile-summary output.  The programs, in
# tests/instr/, are stage0's own (the conformance suite's use std/prof,
# which stage0, frozen, does not have).
#
#   tests/instr_check.sh <w-binary> <trace_check-binary> <tmpdir>
set -u
W=$1
TC=$2
TMP=$3
mkdir -p "$TMP"
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
case $TC in /*) ;; *) TC=$(pwd)/$TC ;; esac
cd "$(dirname "$0")/instr" || exit 2
fail=0
n=0
for prog in summary.w zone_paths.w trap_closes_zones.w under_test.w; do
    cmd=run
    case $prog in *_test.w) cmd=test ;; esac
    rm -f "$TMP/t.json" "$TMP/s.txt"
    "$W" $cmd --instrument=zones --trace-out="$TMP/t.json" --profile-summary "$TMP/s.txt" "$prog" > /dev/null 2>&1
    if ! "$TC" "$TMP/t.json" > "$TMP/implied.txt"; then
        echo "FAIL instr $prog: invalid trace"
        fail=$((fail + 1))
    elif ! cmp -s "$TMP/implied.txt" "$TMP/s.txt"; then
        echo "FAIL instr $prog: trace and summary disagree"
        diff "$TMP/s.txt" "$TMP/implied.txt" | head -10
        fail=$((fail + 1))
    fi
    n=$((n + 1))
done
# default output: w-trace.json in the current directory
rm -rf "$TMP/cwd" && mkdir -p "$TMP/cwd"
cp summary.w "$TMP/cwd/"
(cd "$TMP/cwd" && "$W" run --instrument=zones summary.w > /dev/null 2>&1)
if ! "$TC" "$TMP/cwd/w-trace.json" > /dev/null; then
    echo "FAIL instr: no valid default w-trace.json"
    fail=$((fail + 1))
fi
# instrumentation off: no output file
rm -f "$TMP/cwd/w-trace.json"
(cd "$TMP/cwd" && "$W" run summary.w > /dev/null 2>&1)
if [ -f "$TMP/cwd/w-trace.json" ]; then
    echo "FAIL instr: a trace was written without --instrument"
    fail=$((fail + 1))
fi
n=$((n + 2))
echo "instr tests: $((n - fail)) passed, $fail failed"
[ $fail = 0 ]
