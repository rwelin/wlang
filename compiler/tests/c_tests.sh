#!/bin/sh
# The C target of w1 (milestone 6d): the whole conformance suite with
# W_BACKEND=c, the std tests and the compiler's own tests as C programs.
#
#   compiler/tests/c_tests.sh <w1> <workdir> <cflags> [asan]
#
# The generated C is compiled with $CC -std=c89 -pedantic-errors <cflags>
# -lm.  With "asan", the sanitizer environment and known-failure list are
# used (conformance-known-failures-c-asan.txt).
set -u
W1=$1; WORK=$2; FLAGS=$3; MODE=${4:-}
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-gcc}
XF=$HERE/conformance-known-failures-c.txt
if [ "$MODE" = asan ]; then
    ASAN_OPTIONS=detect_leaks=0:detect_stack_use_after_return=0
    export ASAN_OPTIONS
    XF=$HERE/conformance-known-failures-c-asan.txt
fi
# the runtime must not use the prefix wf_ of W functions
if grep -n 'wf_' "$HERE/rt/head.h" "$HERE/rt/body.c"; then
    echo "FAIL: the C runtime uses the prefix wf_ reserved for W functions"; exit 1
fi
status=0
W_BACKEND=c W_CC=$CC W_CFLAGS="$FLAGS" XFAIL=/dev/null XFAIL_C=$XF JOBS=${JOBS:-4} \
    sh "$HERE/../tests/conformance/run.sh" "$W1" || status=1

# every std module with test blocks
for m in $(grep -l '^test "' "$HERE"/../std/*/*.w | sed 's|.*/std/||; s|/.*||' | sort -u); do
    if "$W1" build --target=c --test -o "$WORK/std_$m.c" "$HERE/../std/$m" &&
       $CC -std=c89 -pedantic-errors $FLAGS -o "$WORK/std_$m" "$WORK/std_$m.c" -lm &&
       "$WORK/std_$m" > "$WORK/std_$m.out" 2>&1; then :; else
        echo "FAIL std test $m (C target)"; cat "$WORK/std_$m.out" 2>/dev/null; status=1
    fi
done
echo "std tests (C target): done"
if (cd "$HERE/src" && "$W1" build --target=c --test --all -o "$WORK/unit.c" .) &&
   $CC -std=c89 -pedantic-errors $FLAGS -o "$WORK/unit" "$WORK/unit.c" -lm &&
   (cd "$HERE/src" && "$WORK/unit") > "$WORK/unit.out" 2>&1; then
    echo "compiler unit tests (C target): $(tail -1 "$WORK/unit.out")"
else
    echo "FAIL compiler unit tests (C target)"; cat "$WORK/unit.out" 2>/dev/null; status=1
fi
exit $status
