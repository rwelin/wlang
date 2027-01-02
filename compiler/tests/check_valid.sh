#!/bin/sh
# Checks with `w1 check` every valid program of the conformance suite that
# is run rather than checked (kinds run, trap, test, instr, c-run): w1 must not
# report any diagnostic for them (since milestone 6c-2 there are no
# temporary X diagnostics either).
#
#   compiler/tests/check_valid.sh <w1>
set -u
W1=$1
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
SUITE=$(cd "$(dirname "$0")/../../tests/conformance" && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/w1valid.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
# the suite's test metadata and layout
. "$SUITE/lib.sh"
pass=0; fail=0
for T in $(list_tests); do
    test_info "$T"
    lib=
    case $kind in
    run|trap|c-run) ;;
    test) lib=--lib ;;
    instr) [ "$cmd" = test ] && lib=--lib ;;
    *) continue ;;
    esac
    # the test's flags, as w1 check takes them (spec build.driver.flag_command,
    # build.driver.flag_once): without the flags of other commands, and
    # --test (w build) also needs no main
    cflags=
    for f in $flags; do
        case $f in
        --diag-format=*|--all) ;;
        --test) lib=--lib ;;
        --lib) [ -z "$lib" ] && cflags="$cflags $f" ;;
        *) cflags="$cflags $f" ;;
        esac
    done
    rm -rf "$TMP/work"; mkdir "$TMP/work"
    copy_test "$T" "$TMP/work"
    (cd "$TMP/work" && "$W1" check --diag-format=codes $lib $cflags "$prog" > /dev/null 2> "$TMP/err")
    if [ -s "$TMP/err" ]; then
        fail=$((fail + 1))
        echo "FAIL $T"
        head -3 "$TMP/err" | sed 's/^/  /'
    else
        pass=$((pass + 1))
    fi
done
echo "check-valid: $pass passed, $fail failed"
[ $fail = 0 ]
