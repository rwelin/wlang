#!/bin/sh
# Lexes and parses every .w file of the conformance suite with `w1 parse`
# (one file at a time, as a single-file root module) and checks that the
# lexical/syntax diagnostics are exactly the expected ones: a file is
# expected to be clean unless its test's .diag names it with an E01xx or
# E02xx code.  Every program of the suite (run, trap, check, test, instr,
# c-run tests, and compile-error tests with later errors) must parse.
#
#   compiler/tests/parse_all.sh <w1>
#
# compiler/known-failures-parse.txt lists files (suite-relative paths, then a
# reason) that w1 is known to get wrong because the spec changed after it
# was written (see SPEC-GAPS.md); a listed file that fails is an expected
# failure, a listed file that passes is an error (remove it from the list).
set -u
W1=$1
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
SUITE=$(cd "$(dirname "$0")/../../tests/conformance" && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/w1parse.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
XFAILF=$(cd "$(dirname "$0")/.." && pwd)/known-failures-parse.txt
pass=0; fail=0; xfail=0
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
        # the expected line for this file, with the path made relative to the file's directory
        base=$(basename "$f")
        want=$(awk -v p="$rel" -v b="$base" '{ split($0, a, ": "); n = split(a[1], q, ":"); path = q[1]; for (i = 2; i < n - 1; i++) path = path ":" q[i]
            if (path == p && $NF ~ /^E0[12]/) { sub(/^[^:]*/, b); print } }' "$diagf")
    fi
    (cd "$(dirname "$f")" && "$W1" parse --diag-format=codes "$(basename "$f")" > /dev/null 2> "$TMP/err")
    st=$?
    got=$(cat "$TMP/err")
    if [ -n "$want" ]; then ws=1; else ws=0; fi
    listed=0
    [ -f "$XFAILF" ] && grep -q "^$f " "$XFAILF" && listed=1
    if [ "$got" = "$want" ] && [ "$st" = "$ws" ]; then
        if [ $listed = 1 ]; then
            fail=$((fail + 1))
            echo "UNEXPECTED PASS $f (remove it from known-failures-parse.txt)"
        else
            pass=$((pass + 1))
        fi
    elif [ $listed = 1 ]; then
        xfail=$((xfail + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $f (status $st)"
        echo "  expected: ${want:-<nothing>}"
        echo "  got:      $(echo "$got" | head -3)"
    fi
done
echo "parse-all: $pass passed, $fail failed, $xfail expected failures"
[ $fail = 0 ]
