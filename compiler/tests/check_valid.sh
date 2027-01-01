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
header() {
    awk -v k="$2" '
        FILENAME !~ /\.meta$/ && !/^\/\// { exit }
        { s = $0; sub(/^\/\/[ \t]*/, "", s)
          if (index(s, k ":") == 1) { s = substr(s, length(k) + 2); sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); out = out (out == "" ? "" : " ") s } }
        END { print out }' "$1"
}
pass=0; fail=0
cd "$SUITE"
for T in $({ for f in */*.w; do [ -f "$f" ] && echo "$f"; done
             for m in */*.meta; do [ -d "${m%.meta}" ] && echo "${m%.meta}/"; done; } | sort); do
    case $T in
    */) name=${T%/}; meta=$name.meta ;;
    *)  name=${T%.w}; meta=$T; [ -f "$name.meta" ] && meta=$name.meta ;;
    esac
    kind=$(header "$meta" kind); cmd=$(header "$meta" cmd); flags=$(header "$meta" flags)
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
    cp -R "${T%/}" "$TMP/work/"
    [ -d "$name.files" ] && cp -R "$name.files/." "$TMP/work/"
    (cd "$TMP/work" && "$W1" check --diag-format=codes $lib $cflags "$(basename "${T%/}")" > /dev/null 2> "$TMP/err")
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
