#!/bin/sh
# Runs the tests of every std module that has some (tools/std_test_modules.sh:
# unit tests and examples), or of the modules given (e.g. str rt/flt), with
# w1 on one target.
#
#   tools/std_test.sh <w1> interp|c|native <workdir> [<cflags> [<module>...]]
#
# interp: `w1 test std/<m>`. c: `w1 build --test --target=c`, compiled
# with $CC (default gcc) -std=c89 -pedantic-errors <cflags> -lm, and run.
# native: `w1 build --test --target=linux-aarch64`, and run (only on an
# aarch64 Linux host; elsewhere it reports a skip). Prints the output of
# each module that fails; exit status 1 if one does.
set -u
W1=$1; TARGET=$2; WORK=$3; FLAGS=${4:-}
shift 3; [ $# -gt 0 ] && shift
CC=${CC:-gcc}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
if [ "$TARGET" = native ] && { [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; }; then
    echo "std tests (native target): skipped (not an aarch64 Linux host)"
    exit 0
fi
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
# every process started from here gets W_CPU_LIMIT seconds of CPU time
# (default 120): a runaway loop fails, and machine load does not count
ulimit -t "${W_CPU_LIMIT:-120}"
status=0
n=0
[ $# -gt 0 ] || set -- $(sh "$ROOT/tools/std_test_modules.sh")
for m in "$@"; do
    o=$WORK/std_$(echo "$m" | tr / _)
    case $TARGET in
    interp) (cd "$WORK" && "$W1" test "$ROOT/std/$m") > "$o.out" 2>&1 ;;
    c)      (cd "$WORK" && "$W1" build --test --target=c -o "$o.c" "$ROOT/std/$m") > "$o.out" 2>&1 &&
                $CC -std=c89 -pedantic-errors $FLAGS -o "$o" "$o.c" -lm >> "$o.out" 2>&1 &&
                (cd "$WORK" && "$o") > "$o.out" 2>&1 ;;
    native) (cd "$WORK" && "$W1" build --test --target=linux-aarch64 -o "$o" "$ROOT/std/$m") > "$o.out" 2>&1 &&
                (cd "$WORK" && "$o") > "$o.out" 2>&1 ;;
    *)      echo "std_test.sh: unknown target $TARGET" >&2; exit 2 ;;
    esac
    if [ $? = 0 ]; then n=$((n + 1)); else
        echo "FAIL std test $m ($TARGET)"; cat "$o.out"; status=1
    fi
done
echo "std tests ($TARGET): $n modules passed"
exit $status
