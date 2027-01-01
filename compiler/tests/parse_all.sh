#!/bin/sh
# Lexes and parses every .w file of the conformance suite with `w1 parse`
# (one file at a time, as a single-file root module) and checks that the
# lexical/syntax diagnostics are exactly the expected ones: a file is
# expected to be clean unless its test's .diag names it with an E01xx or
# E02xx code (except in the 24-* sections, whose E02xx diagnostics are
# about spliced code, which the checker checks: stmt.expr.call by
# macro.loc.rule).  Every program of the suite (run, trap, check, test, instr,
# c-run tests, and compile-error tests with later errors) must parse.
#
#   compiler/tests/parse_all.sh <w1>
set -u
W1=$1
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
SUITE=$(cd "$(dirname "$0")/../../tests/conformance" && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/w1parse.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
cd "$SUITE"
for f in $(find . -name '*.w' | sed 's|^\./||' | sort); do
    sect=${f%%/*}
    rest=${f#*/}
    case $rest in
    */*) tname=${rest%%/*}; rel=${rest#*/} ;;   # inside a directory test
    *)   tname=${rest%.w}; rel=$rest ;;
    esac
    diagf=$sect/$tname.diag
    want=
    if [ -f "$diagf" ]; then
        syn='^E0[12]'
        case $sect in 24-*) syn='^E01' ;; esac
        # the expected line for this file, with the path made relative to the file's directory
        base=$(basename "$f")
        want=$(awk -v p="$rel" -v b="$base" -v syn="$syn" '{ split($0, a, ": "); n = split(a[1], q, ":"); path = q[1]; for (i = 2; i < n - 1; i++) path = path ":" q[i]
            if (path == p && $NF ~ syn) { sub(/^[^:]*/, b); print } }' "$diagf")
    fi
    (cd "$(dirname "$f")" && "$W1" parse --diag-format=codes "$(basename "$f")" > /dev/null 2> "$TMP/err")
    st=$?
    got=$(cat "$TMP/err")
    if [ -n "$want" ]; then ws=1; else ws=0; fi
    if [ "$got" = "$want" ] && [ "$st" = "$ws" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $f (status $st)"
        echo "  expected: ${want:-<nothing>}"
        echo "  got:      $(echo "$got" | head -3)"
    fi
done
echo "parse-all: $pass passed, $fail failed"
[ $fail = 0 ]
