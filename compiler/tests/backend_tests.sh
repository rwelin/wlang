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
# native: only on an aarch64 Linux host (elsewhere it reports a skip); it
# also checks the rejection of #foreign (mem.target.native_foreign).
set -u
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
if [ "$TARGET" = c ] && grep -n 'wf_' "$HERE/rt/head.h" "$HERE/rt/body.c"; then
    echo "FAIL: the C runtime uses the prefix wf_ reserved for W functions"; exit 1
fi

# build DIR OUT ARGS...: `w1 build` of a test program for the target (in
# DIR) into the executable OUT
build() {
    dir=$1; out=$2; shift 2
    if [ "$TARGET" = c ]; then
        (cd "$dir" && "$W1" build --target=c -o "$out.c" "$@") &&
            $CC -std=c89 -pedantic-errors $FLAGS -o "$out" "$out.c" -lm
    else
        (cd "$dir" && "$W1" build --target=linux-aarch64 -o "$out" "$@")
    fi
}

status=0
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

CC=$CC sh "$HERE/../tools/std_test.sh" "$W1" "$TARGET" "$WORK/std" "$FLAGS" $MODS || status=1
# the compiler's unit tests (not with a list)
if [ -n "$LIST" ]; then
    :
elif build "$HERE/src" "$WORK/unit" --test --all . && (cd "$HERE/src" && "$WORK/unit") > "$WORK/unit.out" 2>&1; then
    echo "compiler unit tests ($TARGET target): $(tail -1 "$WORK/unit.out")"
else
    echo "FAIL compiler unit tests ($TARGET target)"; tail -20 "$WORK/unit.out" 2>/dev/null; status=1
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
    elif ! grep -q 'mem.target.native_foreign' "$WORK/foreign/out" || [ -e "$WORK/foreign/f" ]; then
        echo "FAIL #foreign: wrong message or output written"; cat "$WORK/foreign/out"; status=1
    else
        echo "native #foreign rejection: ok"
    fi
fi
exit $status
