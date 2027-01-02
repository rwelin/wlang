#!/bin/sh
# The error-return trace's gate on native code (docs/design.md decision
# 91): for each program, tools/asmdiff.py on its linux-aarch64 builds with
# --error-trace=off and on and its `w1 dump-ir --target=linux-aarch64`.
# Without programs, the trace tests of tests/conformance/10-errors.
# Exits 1 if any program is flagged or cannot be built.
#
#   tools/trace_gate.sh W1 [PROG.w...]
set -u
w1=$1; shift
root=$(cd "$(dirname "$0")/.." && pwd)
export W_STD="${W_STD:-$root/std}"
[ $# -gt 0 ] || set -- "$root"/tests/conformance/10-errors/trace_*.w
out=$(mktemp -d "${TMPDIR:-/tmp}/trace_gate.XXXXXX")
trap 'rm -rf "$out"' EXIT
st=0
for p in "$@"; do
    t=$(basename "$p" .w)
    # kind: compile-error tests build nothing
    if grep -q '^// kind: compile-error' "$p"; then continue; fi
    if ! { "$w1" build --target=linux-aarch64 -o "$out/$t.on" "$p" &&
           "$w1" build --target=linux-aarch64 --error-trace=off -o "$out/$t.off" "$p" &&
           "$w1" dump-ir --target=linux-aarch64 "$p" > "$out/$t.ir"; } 2> "$out/$t.err"; then
        echo "$t: cannot build"; sed 's/^/  /' "$out/$t.err" | head -5; st=1; continue
    fi
    if python3 "$root/tools/asmdiff.py" "$out/$t.off" "$out/$t.on" "$out/$t.ir" > "$out/$t.gate"; then
        echo "$t: ok ($(sed -n 2p "$out/$t.gate"))"
    else
        echo "$t: FLAGGED"; sed 's/^/  /' "$out/$t.gate"; st=1
    fi
done
exit $st
