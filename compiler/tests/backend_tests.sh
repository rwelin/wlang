#!/bin/sh
# The C or native target of w1: the whole conformance suite through the
# target (run.sh W_BACKEND=c|native), the std tests and the compiler's own
# tests as programs of the target.
#
#   compiler/tests/backend_tests.sh <w1> <workdir> c <config> <cflags> [<list>]
#   compiler/tests/backend_tests.sh <w1> <workdir> native
#
# <list> (e.g. tests/c_smoke.txt, whose header describes the format): only
# the conformance tests and std modules it names (at least one of each),
# not the unit tests.
#
# c: the generated C is compiled with $CC -std=c89 -pedantic-errors
# <cflags> -lm; <config> (c, c-emul or c-asan) selects the known failures
# of compiler/known-failures.txt, and c-asan the sanitizer environment.
# c-emul and c-asan compile and run only the programs that exercise what
# they check (tests/c_select.sh); c-emul compiles the others with
# -fsyntax-only and has no unit tests (boot-c89only runs the whole
# compiler so built). native: only on an aarch64 Linux host (elsewhere it
# reports a skip); it also checks the rejection of #foreign
# (mem.target.native_foreign).
#
# The builds share make's job slots (tools/slot.sh): the suite lends its
# own slot while it runs, and builds up to JOBS (default 4) programs at a
# time, each under a slot, the unit tests (its longest build) first:
#
#   backend_tests.sh   lends its slot ...................... takes it back
#     unit tests       [build, in the background] ........ run
#     run.sh                [build][build][build] ... runs
#     std_test.sh                                 [module][module] ...
#
# Under make -j4 every build waits for one of the 4 slots, which the other
# checks share: no more than 4 jobs run at once, and a suite that is left
# alone at the end gets all 4.
set -u
# (internal) backend_tests.sh --build W1 TARGET FLAGS DIR OUT ARGS...:
# `w1 build` of a test program for the target (in DIR) into the
# executable OUT
if [ "${1:-}" = --build ]; then
    W1=$2; TARGET=$3; FLAGS=$4; dir=$5; out=$6; shift 6
    if [ "$TARGET" = c ]; then
        (cd "$dir" && "$W1" build --target=c -o "$out.c" "$@") &&
            ${CC:-gcc} -std=c89 -pedantic-errors $FLAGS -o "$out" "$out.c" -lm
    else
        (cd "$dir" && "$W1" build --target=linux-aarch64 -o "$out" "$@")
    fi
    exit
fi
W1=$1; WORK=$2; TARGET=$3; CONFIG=${4:-$TARGET}; FLAGS=${5:-}; LIST=${6:-}
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-gcc}
if [ "$TARGET" = native ] && { [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; }; then
    echo "native tests: skipped (not an aarch64 Linux host)"
    exit 0
fi
if [ "$CONFIG" = c-asan ]; then
    ASAN_OPTIONS=detect_leaks=0:detect_stack_use_after_return=0
    export ASAN_OPTIONS
fi
# the C runtime must not use the prefix wf_ of W functions
if [ "$TARGET" = c ] && grep -n 'wf_' "$HERE/../std/rt/c/head.h" "$HERE/../std/rt/c/body.c"; then
    echo "FAIL: the C runtime uses the prefix wf_ reserved for W functions"; exit 1
fi

SLOT="sh $HERE/../tools/slot.sh"
$SLOT --lend
trap '$SLOT --return' EXIT
W_JOB=$SLOT; JOBS=${JOBS:-4}; export W_JOB JOBS CC
case $CONFIG in
c-emul) W_CSELECT="sh $HERE/tests/c_select.sh $CONFIG"; W_CSYNTAX=1; export W_CSELECT W_CSYNTAX ;;
c-asan) W_CSELECT="sh $HERE/tests/c_select.sh $CONFIG"; export W_CSELECT ;;
esac

status=0
# the compiler's unit tests (not with a list, nor on c-emul): built first,
# in the background
UNIT=
if [ -z "$LIST" ] && [ "$CONFIG" != c-emul ]; then
    UNIT=1
    rm -f "$WORK/unit"
    $SLOT sh "$0" --build "$W1" "$TARGET" "$FLAGS" "$HERE/src" "$WORK/unit" --test --all . > "$WORK/unit.out" 2>&1 &
    unit_pid=$!
fi
# the list: conformance tests (as run.sh filters) and std modules, each of
# which must exist
TESTS=; MODS=
if [ -n "$LIST" ]; then
    for t in $(sed 's/#.*//' "$LIST"); do
        case $t in
        std/*) MODS="$MODS ${t#std/}"; [ -d "$HERE/../$t" ] ;;
        *)     TESTS="$TESTS $t"; [ -e "$HERE/../tests/conformance/$t" ] ;;
        esac || { echo "FAIL $LIST: no test $t"; status=1; }
    done
    # (an empty part would select everything)
    [ -n "$TESTS" ] && [ -n "$MODS" ] || { echo "FAIL $LIST: needs tests and std modules"; exit 1; }
fi
W_BACKEND=$TARGET W_CONFIG=$CONFIG W_CC=$CC W_CFLAGS="$FLAGS" XFAIL=$HERE/known-failures.txt JOBS=${JOBS:-4} \
    sh "$HERE/../tests/conformance/run.sh" "$W1" $TESTS || status=1

sh "$HERE/../tools/std_test.sh" "$W1" "$TARGET" "$WORK/std" "$FLAGS" $MODS || status=1
if [ -z "$UNIT" ]; then
    :
elif wait $unit_pid && (cd "$HERE/src" && "$WORK/unit") > "$WORK/unit.out" 2>&1; then
    echo "compiler unit tests ($CONFIG): $(tail -1 "$WORK/unit.out")"
else
    echo "FAIL compiler unit tests ($CONFIG)"; tail -20 "$WORK/unit.out" 2>/dev/null; status=1
fi

# mem.target.native_foreign: a clear message, status 1, no output file
if [ "$TARGET" = native ]; then
    mkdir -p "$WORK/foreign"
    cat > "$WORK/foreign/f.w" <<'W'
c :: import "std/c"
puts :: #foreign "puts" unsafe fn(s: rawptr) -> c.int
main :: fn(sys: *System) -> int {
    unsafe { _ = puts(cast(rawptr, cast(uint, 0))) }
    return 0
}
W
    rm -f "$WORK/foreign/f"
    if (cd "$WORK/foreign" && "$W1" build --target=linux-aarch64 -o f f.w) > "$WORK/foreign/out" 2>&1; then
        echo "FAIL #foreign: the build succeeded"; status=1
    elif ! grep -q '#foreign functions are not supported' "$WORK/foreign/out" || [ -e "$WORK/foreign/f" ]; then
        echo "FAIL #foreign: wrong message or output written"; cat "$WORK/foreign/out"; status=1
    else
        echo "native #foreign rejection: ok"
    fi
fi
exit $status
