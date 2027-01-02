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
#   XFAIL=FILE      the implementation's known failures (default: none):
#                   lines "CONFIG TEST REASON" ('#' starts a comment); a
#                   line applies when CONFIG is W_CONFIG or *
#   W_CONFIG=NAME   the configuration under test (default: the backend,
#                   interp, c or native; e.g. c-asan)
#   W_CPU_LIMIT=SECS  CPU time limit of each process a test runs (the
#                   compiler, the C compiler, the program; default 120):
#                   ulimit -t, which machine load does not inflate
#   W_TIMEOUT=SECS  wall-clock limit per command (default 1200), a backstop
#                   against a test that blocks, if timeout(1) exists
#   VERBOSE=1       print every test, not only failures
#   KEEP=1          keep the scratch directory
#   W_BACKEND=c     run the run/trap/test/instr tests through the C target
#                   instead of the compiler's own runner (default: interp),
#                   and only the tests that run a program (README "Backends"):
#                   w build --target=c FLAGS [--test] PROG, then
#                   $W_CC -std=c89 -pedantic-errors $W_CFLAGS (W_CC
#                   defaults to cc), then the executable, named PROG so that
#                   its argv[0] is PROG as with `w run`.  The expected
#                   results are the same, except NAME.c.stderr, if it
#                   exists, for the executables built without --test.
#   W_BACKEND=native  the same through the native target: w build
#                   --target=linux-aarch64 -o PROG FLAGS [--test] PROG, then
#                   the executable.
#   JOBS=N          W_BACKEND=c/native: build N programs in parallel
#                   (default 4; needs xargs -P, else serial)
#   W_JOB=CMD       W_BACKEND=c/native: a command prefix for each of those
#                   builds (e.g. one that waits for a job slot)
#   W_CSELECT=CMD   W_BACKEND=c: which programs to compile and run: after
#                   `w build`, `CMD FILE.c TEST RULE...`; a nonzero status
#                   leaves the test out (counted as not selected), or with
#                   W_CSYNTAX=1 only compiles its C with -fsyntax-only
#                   (counted as compiled only; a compile error fails it)
#
# Exit status 0 iff no test failed (expected failures listed in XFAIL that
# still fail do not count; an XFAIL test that passes does).
set -u
# (internal) run.sh --cbuild W TMP T: builds test T for W_BACKEND=c
if [ "${1:-}" = --cbuild ]; then CBUILD=1; shift; else CBUILD=; fi
if [ $# -lt 1 ]; then
    echo "usage: $0 <compiler> [filter...]" >&2
    exit 2
fi
W=$1
shift
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
SUITE=$(cd "$(dirname "$0")" && pwd)
BACKEND=${W_BACKEND:-interp}
CONFIG=${W_CONFIG:-$BACKEND}
XFAIL=${XFAIL:-/dev/null}
case $XFAIL in /*) ;; *) XFAIL=$(pwd)/$XFAIL ;; esac
# the limits of every command a test runs: CPU time (a runaway loop) and a
# generous wall clock (a command that blocks); `limit;` begins the subshell
# that runs the command (ulimit applies to each process separately)
CPU=${W_CPU_LIMIT:-120}
limit() { ulimit -t "$CPU"; }
TO=
if command -v timeout > /dev/null 2>&1; then TO="timeout ${W_TIMEOUT:-1200}"; fi

# The normalisation applied to standard output and standard error before
# comparison (README "Normalisation"): drop backtraces, mask generation
# numbers, the implementation-defined resource-trap messages, the program
# name of a write error at exit and the line and column of locations in std.
normalise() {
    awk '
        bt && /^    / { next }
        { bt = 0 }
        $0 == "  backtrace:" { bt = 1; next }
        /^  (in the expansion of |written by the quote at |written at )/ { next }
        { gsub(/generation [0-9]+/, "generation G")
          sub(/^trap: frame region: .*/, "trap: frame region: ...")
          sub(/^trap: stack overflow: .*/, "trap: stack overflow: ...")
          sub(/^.*: write error: /, "PROG: write error: ")
          s = $0; t = ""
          while (match(s, /std\/[^ :]*\.w:[0-9]+:[0-9]+/)) {
              m = substr(s, RSTART, RLENGTH)
              sub(/:[0-9]+:[0-9]+$/, ":LINE:COL", m)
              t = t substr(s, 1, RSTART - 1) m
              s = substr(s, RSTART + RLENGTH)
          }
          print t s }' "$1"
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

# test_info T: sets name meta prog base kind flags args cmd stderr_mode
# stdout_mode rules
test_info() {
    case $1 in
    */) name=${1%/}; meta=$SUITE/$name.meta; prog=$(basename "$name") ;;
    *)  name=${1%.w}; meta=$SUITE/$1; prog=$(basename "$1")
        [ -f "$SUITE/$name.meta" ] && meta=$SUITE/$name.meta ;;
    esac
    base=$SUITE/$name
    kind=$(header "$meta" kind)
    flags=$(header "$meta" flags)
    args=$(header "$meta" args)
    cmd=$(header "$meta" cmd)
    stderr_mode=$(header "$meta" stderr)
    stdout_mode=$(header "$meta" stdout)
    rules=$(header "$meta" rules)
}

# W_BACKEND=c/native: the tests that run a program, and where their
# executable is. With W_BACKEND set only these tests run: the others
# (check, compile-error) do exactly what they do in the interpreter
# configuration.
uses_c() {
    case $kind in
    c-run) return 0 ;;
    run|trap|test|instr) [ "$BACKEND" = c ] || [ "$BACKEND" = native ] ;;
    *) return 1 ;;
    esac
}
cdir() { echo "$TMP/c/$(echo "$1" | tr '/.' '__')"; }

# cbuild T: w build --target=c, then the C compiler; the executable is
# $(cdir T)/bin/PROG, the status of the first failing step is in status
cbuild() {
    test_info "$1"
    d=$(cdir "$1")
    rm -rf "$d"; mkdir -p "$d/work" "$d/bin"
    cp -R "$SUITE/${1%/}" "$d/work/"
    [ -d "$base.files" ] && cp -R "$base.files/." "$d/work/"
    bflags=
    case $kind in
    test) bflags=--test ;;
    instr) bflags="--instrument=zones --profile-summary=$TMP/summary"
           [ "$cmd" = test ] && bflags="$bflags --test" ;;
    esac
    if [ "$BACKEND" = native ] && [ "$kind" != c-run ]; then
        if (limit; cd "$d/work" && $TO "$W" build --target=linux-aarch64 -o "$d/bin/$prog" $bflags $flags "$prog" \
                < /dev/null > "$d/out" 2> "$d/err"); then
            echo 0 > "$d/status"
        else
            echo $? > "$d/status"
        fi
        return
    fi
    if ! (limit; cd "$d/work" && $TO "$W" build --target=c -o "$d/prog.c" $bflags $flags "$prog" \
            < /dev/null > "$d/out" 2> "$d/err"); then
        echo $? > "$d/status"
        return
    fi
    # (not selected: S compiled only, N left out)
    cout="-o $d/bin/$prog"; ok=0
    if [ -n "${W_CSELECT:-}" ] && ! $W_CSELECT "$d/prog.c" "$1" $rules; then
        [ "${W_CSYNTAX:-}" = 1 ] || { echo N > "$d/status"; return; }
        cout=-fsyntax-only; ok=S
    fi
    if (limit; $TO ${W_CC:-cc} -std=c89 -pedantic-errors ${W_CFLAGS:-} $cout "$d/prog.c" -lm \
            > "$d/out" 2> "$d/err"); then
        echo $ok > "$d/status"
    else
        echo $? > "$d/status"
    fi
}

if [ -n "$CBUILD" ]; then
    TMP=$1
    cbuild "$2"
    exit 0
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/wconf.XXXXXX") || exit 2
if [ "${KEEP:-}" = 1 ]; then echo "scratch: $TMP"; else trap 'rm -rf "$TMP"' EXIT; fi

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

# W_BACKEND=c/native: build all programs first (in parallel when possible)
if { [ "$BACKEND" = c ] || [ "$BACKEND" = native ]; } && [ "${UPDATE:-}" != 1 ]; then
    : > "$TMP/cbuild.list"
    for T in $tests; do
        selected || continue
        test_info "$T"
        uses_c && echo "$T" >> "$TMP/cbuild.list"
    done
    mkdir -p "$TMP/c"
    if [ -s "$TMP/cbuild.list" ]; then
        if xargs -P 1 -n 1 true < /dev/null > /dev/null 2>&1; then
            xargs -P "${JOBS:-4}" -n 1 ${W_JOB:-} sh "$SUITE/run.sh" --cbuild "$W" "$TMP" < "$TMP/cbuild.list"
        else
            while read -r T; do cbuild "$T"; done < "$TMP/cbuild.list"
        fi
    fi
fi

pass=0; fail=0; xfail=0; xpass=0; skipped=0; unselected=0; syntax=0
failed_list=
for T in $tests; do
    selected || continue
    test_info "$T"
    if [ "$BACKEND" != interp ] && [ -n "$kind" ] && ! uses_c; then
        skipped=$((skipped + 1)); continue
    fi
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
    # the program's standard output: a file, or /dev/full (stdout: full)
    out=$TMP/out.raw
    : > "$TMP/out.raw"
    if [ "$stdout_mode" = full ]; then
        if [ ! -w /dev/full ]; then nofull=$((${nofull:-0} + 1)); continue; fi
        out=/dev/full
    fi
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
    if uses_c && [ "${UPDATE:-}" != 1 ]; then
        # the executable built by cbuild (c-run: always; others: W_BACKEND=c)
        d=$(cdir "$T")
        [ -f "$d/status" ] || cbuild "$T"
        if [ "$BACKEND" = native ] && [ "$kind" != c-run ]; then
            set -- build --target=linux-aarch64 $flags "$prog"
        else
            set -- build --target=c $flags "$prog"
        fi
        st=$(cat "$d/status")
        case $st in
        N) unselected=$((unselected + 1)); continue ;;
        S) syntax=$((syntax + 1)); continue ;;
        esac
        if [ "$st" = 0 ]; then
            # (the outer subshell reports a death by SIGABRT, to /dev/null)
            ( (limit; cd "$TMP/work" && PATH="$d/bin:$PATH" exec $TO "$prog" $args) < "$stdin" > "$out" \
                2> "$TMP/err.raw"; exit $?) 2> /dev/null
        else
            cp "$d/out" "$TMP/out.raw"; cp "$d/err" "$TMP/err.raw"
            (exit "$st")
        fi
    elif [ "$kind" = c-run ]; then
        # build C, compile it as C89, run the executable
        (limit; cd "$TMP/work" && rm -f "$TMP/prog.c" "$TMP/prog" &&
            $TO "$W" "$@" < /dev/null > "$TMP/out.raw" 2> "$TMP/err.raw" &&
            $TO ${W_CC:-cc} -std=c89 -pedantic-errors ${W_CFLAGS:-} -o "$TMP/prog" "$TMP/prog.c" -lm \
                > "$TMP/out.raw" 2> "$TMP/err.raw" &&
            $TO "$TMP/prog" $args < "$stdin" > "$out" 2> "$TMP/err.raw")
    else
        (limit; cd "$TMP/work" && $TO "$W" "$@" < "$stdin" > "$out" 2> "$TMP/err.raw")
    fi
    code=$?
    normalise "$TMP/out.raw" > "$TMP/out"
    normalise "$TMP/err.raw" > "$TMP/err"
    errfile=$base.stderr
    [ "$kind" = compile-error ] && errfile=$base.diag
    # an executable of the c target built without --test (README "Backends")
    if [ -f "$base.c.stderr" ] && { [ "$kind" = c-run ] || { [ "$BACKEND" = c ] && [ "$kind" != test ]; }; }; then
        errfile=$base.c.stderr
    fi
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
    known=$(awk -v c="$CONFIG" -v t="$T" '($1 == c || $1 == "*") && $2 == t { $1 = $2 = ""; sub(/^ +/, ""); print; exit }' "$XFAIL")
    if [ -z "$why" ]; then
        if [ -n "$known" ]; then
            echo "XPASS $T (listed for $CONFIG in $XFAIL: remove it)"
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
echo "conformance${W_BACKEND:+ ($BACKEND backend)}: $pass passed, $fail failed, $xfail expected failures, $xpass unexpected passes${W_BACKEND:+; $skipped backend-independent tests not run (they run in the interpreter configuration)}${W_CSELECT:+; not selected by W_CSELECT: $unselected left out, $syntax compiled only}${nofull:+; $nofull not run without a writable /dev/full}"
[ $fail = 0 ] && [ $xpass = 0 ]
