#!/bin/sh
# W conformance suite runner (see README.md in this directory).
#
#   tests/conformance/run.sh <compiler> [filter...]
#
# <compiler> is the `w` driver of the implementation under test (spec §20.2).
# A filter selects the tests whose path (relative to this directory, e.g.
# "08-statements/switch_dup.w") contains it; several filters are or-ed.
#
# Environment:
#   UPDATE=1        rewrite the expected files from the actual results
#                   (review the diff by hand before committing!)
#   XFAIL=FILE      known-failure list (default: known-failures.txt here;
#                   XFAIL=/dev/null runs strictly)
#   W_TIMEOUT=SECS  per-command time limit (default 60) if timeout(1) exists
#   VERBOSE=1       print every test, not only failures
#   KEEP=1          keep the scratch directory
#
# Exit status 0 iff no test failed (expected failures listed in XFAIL that
# still fail do not count; an XFAIL test that passes does).
set -u
if [ $# -lt 1 ]; then
    echo "usage: $0 <compiler> [filter...]" >&2
    exit 2
fi
W=$1
shift
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
SUITE=$(cd "$(dirname "$0")" && pwd)
XFAIL=${XFAIL:-$SUITE/known-failures.txt}
case $XFAIL in /*) ;; *) XFAIL=$(pwd)/$XFAIL ;; esac
TMO=${W_TIMEOUT:-60}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wconf.XXXXXX") || exit 2
if [ "${KEEP:-}" = 1 ]; then echo "scratch: $TMP"; else trap 'rm -rf "$TMP"' EXIT; fi
TO=
if command -v timeout > /dev/null 2>&1; then TO="timeout $TMO"; fi

# The normalisation applied to standard output and standard error before
# comparison (README "Normalisation"): drop backtraces, mask generation
# numbers and the implementation-defined resource-trap messages.
normalise() {
    awk '
        bt && /^    / { next }
        { bt = 0 }
        $0 == "  backtrace:" { bt = 1; next }
        { gsub(/generation [0-9]+/, "generation G")
          sub(/^trap: frame region: .*/, "trap: frame region: ...")
          sub(/^trap: stack overflow: .*/, "trap: stack overflow: ...")
          print }' "$1"
}

# header KEY FILE: the values of "// KEY: value" lines of the leading
# comment block, joined by spaces.
header() {
    awk -v k="$2" '
        FILENAME !~ /\.meta$/ && !/^\/\// { exit }
        { s = $0; sub(/^\/\/[ \t]*/, "", s)
          if (index(s, k ":") == 1) { s = substr(s, length(k) + 2); sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); out = out (out == "" ? "" : " ") s } }
        END { print out }' "$1"
}

# list all tests: S/NAME.w (a file test) and S/NAME/ with S/NAME.meta
tests=$(cd "$SUITE" && {
    for f in */*.w; do [ -f "$f" ] && echo "$f"; done
    for m in */*.meta; do [ -d "${m%.meta}" ] && echo "${m%.meta}/"; done
} | sort)

FILTERS="$*"
selected() {
    [ -z "$FILTERS" ] && return 0
    for p in $FILTERS; do
        case $T in *"$p"*) return 0 ;; esac
    done
    return 1
}

pass=0; fail=0; xfail=0; xpass=0; skipped=0
failed_list=
for T in $tests; do
    selected || continue
    case $T in
    */) name=${T%/}; meta=$SUITE/$name.meta; prog=$(basename "$name") ;;
    *)  name=${T%.w}; meta=$SUITE/$T; prog=$(basename "$T")
        [ -f "$SUITE/$name.meta" ] && meta=$SUITE/$name.meta ;;
    esac
    base=$SUITE/$name
    kind=$(header "$meta" kind)
    flags=$(header "$meta" flags)
    args=$(header "$meta" args)
    cmd=$(header "$meta" cmd)
    stderr_mode=$(header "$meta" stderr)
    rules=$(header "$meta" rules)
    if [ -z "$kind" ] || [ -z "$rules" ]; then
        echo "BAD  $T: missing kind: or rules: header"
        fail=$((fail + 1)); failed_list="$failed_list $T"
        continue
    fi
    # fresh working directory holding only this test's program
    rm -rf "$TMP/work"; mkdir "$TMP/work"
    cp -R "$SUITE/${T%/}" "$TMP/work/"
    [ -d "$base.files" ] && cp -R "$base.files/." "$TMP/work/"
    stdin=/dev/null
    [ -f "$base.stdin" ] && stdin=$base.stdin
    rm -f "$TMP/summary"
    want_code=0
    case $kind in
    run)           set -- run $flags "$prog" $args ;;
    trap)          set -- run $flags "$prog" $args; want_code=134 ;;
    check)         set -- check $flags "$prog" ;;
    compile-error) set -- ${cmd:-check} --diag-format=codes $flags "$prog" $args; want_code=1 ;;
    test)          set -- test $flags "$prog" ;;
    instr)         set -- ${cmd:-run} --instrument=zones --profile-summary="$TMP/summary" $flags "$prog" $args ;;
    c-run)         set -- build --target=c -o "$TMP/prog.c" $flags "$prog" ;;
    *) echo "BAD  $T: unknown kind '$kind'"; fail=$((fail + 1)); failed_list="$failed_list $T"; continue ;;
    esac
    [ -f "$base.code" ] && want_code=$(cat "$base.code")
    if [ "$kind" = c-run ]; then
        # build C, compile it as C89, run the executable
        (cd "$TMP/work" && rm -f "$TMP/prog.c" "$TMP/prog" &&
            $TO "$W" "$@" < /dev/null > "$TMP/out.raw" 2> "$TMP/err.raw" &&
            ${W_CC:-cc} -std=c89 -pedantic-errors ${W_CFLAGS:-} -o "$TMP/prog" "$TMP/prog.c" -lm \
                > "$TMP/out.raw" 2> "$TMP/err.raw" &&
            $TO "$TMP/prog" $args < "$stdin" > "$TMP/out.raw" 2> "$TMP/err.raw")
    else
        (cd "$TMP/work" && $TO "$W" "$@" < "$stdin" > "$TMP/out.raw" 2> "$TMP/err.raw")
    fi
    code=$?
    normalise "$TMP/out.raw" > "$TMP/out"
    normalise "$TMP/err.raw" > "$TMP/err"
    errfile=$base.stderr
    [ "$kind" = compile-error ] && errfile=$base.diag
    if [ "${UPDATE:-}" = 1 ]; then
        if [ -s "$TMP/out" ]; then cp "$TMP/out" "$base.stdout"; else rm -f "$base.stdout"; fi
        if [ "$stderr_mode" != ignore ]; then
            if [ -s "$TMP/err" ] || [ "$kind" = compile-error ]; then cp "$TMP/err" "$errfile"; else rm -f "$errfile"; fi
        fi
        if [ "$kind" = instr ]; then
            if [ -f "$TMP/summary" ]; then cp "$TMP/summary" "$base.summary"; else rm -f "$base.summary"; fi
        fi
        dflt=0
        case $kind in trap) dflt=134 ;; compile-error) dflt=1 ;; esac
        if [ "$code" != "$dflt" ]; then echo "$code" > "$base.code"; else rm -f "$base.code"; fi
        echo "updated $T"
        continue
    fi
    why=
    [ "$code" = "$want_code" ] || why="exit status $code, expected $want_code"
    if [ -f "$base.stdout" ]; then
        normalise "$base.stdout" | cmp -s - "$TMP/out" || why="${why:+$why; }stdout differs"
    elif [ -s "$TMP/out" ]; then why="${why:+$why; }unexpected stdout"; fi
    if [ "$stderr_mode" != ignore ]; then
        if [ -f "$errfile" ]; then
            normalise "$errfile" | cmp -s - "$TMP/err" || why="${why:+$why; }stderr differs"
        elif [ -s "$TMP/err" ]; then why="${why:+$why; }unexpected stderr"; fi
    fi
    if [ "$kind" = instr ]; then
        if [ ! -f "$TMP/summary" ]; then why="${why:+$why; }no profile summary written"
        elif ! cmp -s "$base.summary" "$TMP/summary"; then why="${why:+$why; }profile summary differs"; fi
    fi
    known=
    if [ -f "$XFAIL" ]; then
        known=$(awk -v t="$T" '$1 == t { $1 = ""; sub(/^ /, ""); print; exit }' "$XFAIL")
    fi
    if [ -z "$why" ]; then
        if [ -n "$known" ]; then
            echo "XPASS $T (listed in $(basename "$XFAIL"): remove it)"
            xpass=$((xpass + 1)); failed_list="$failed_list $T"
        else
            pass=$((pass + 1))
            [ "${VERBOSE:-}" = 1 ] && echo "ok   $T"
        fi
    elif [ -n "$known" ]; then
        xfail=$((xfail + 1))
        [ "${VERBOSE:-}" = 1 ] && echo "XFAIL $T: $known"
    else
        fail=$((fail + 1)); failed_list="$failed_list $T"
        echo "FAIL $T: $why"
        echo "     command: (cd $(dirname "$T") && w $*)"
        if [ -f "$base.stdout" ]; then normalise "$base.stdout" | diff - "$TMP/out" | head -15
        else head -10 "$TMP/out"; fi
        if [ "$stderr_mode" != ignore ]; then
            if [ -f "$errfile" ]; then normalise "$errfile" | diff - "$TMP/err" | head -15
            else head -10 "$TMP/err"; fi
        fi
        [ "$kind" = instr ] && [ -f "$TMP/summary" ] && diff "$base.summary" "$TMP/summary" | head -10
    fi
done
[ "${UPDATE:-}" = 1 ] && exit 0
echo "conformance: $pass passed, $fail failed, $xfail expected failures, $xpass unexpected passes"
[ $fail = 0 ] && [ $xpass = 0 ]
