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
#
# JOBS=N (default 1) tests N modules at a time, each under the command
# prefix W_JOB if set (as tests/conformance/run.sh does). On the c target
# W_CSELECT and W_CSYNTAX select the modules as run.sh selects tests: the
# module std/M is the test std/M with the rule std.M.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# (internal) std_test.sh --one W1 TARGET WORK FLAGS M: one module; its
# output is WORK/std_M.out, its result WORK/std_M.status (0 passed, S
# compiled only, N not selected, else failed)
if [ "${1:-}" = --one ]; then
    W1=$2; TARGET=$3; WORK=$4; FLAGS=$5; m=$6
    o=$WORK/std_$(echo "$m" | tr / _)
    st=0
    case $TARGET in
    interp) (cd "$WORK" && "$W1" test "$ROOT/std/$m") > "$o.out" 2>&1 || st=1 ;;
    c)      if ! (cd "$WORK" && "$W1" build --test --target=c -o "$o.c" "$ROOT/std/$m") > "$o.out" 2>&1; then
                st=1
            elif [ -n "${W_CSELECT:-}" ] && ! $W_CSELECT "$o.c" "std/$m" "std.$(echo "$m" | tr / .)"; then
                st=N
                if [ "${W_CSYNTAX:-}" = 1 ]; then
                    st=S
                    $CC -std=c89 -pedantic-errors $FLAGS -fsyntax-only "$o.c" >> "$o.out" 2>&1 || st=1
                fi
            else
                $CC -std=c89 -pedantic-errors $FLAGS -o "$o" "$o.c" -lm >> "$o.out" 2>&1 &&
                    (cd "$WORK" && "$o") > "$o.out" 2>&1 || st=1
            fi ;;
    native) (cd "$WORK" && "$W1" build --test --target=linux-aarch64 -o "$o" "$ROOT/std/$m") > "$o.out" 2>&1 &&
                (cd "$WORK" && "$o") > "$o.out" 2>&1 || st=1 ;;
    esac
    echo $st > "$o.status"
    exit 0
fi
W1=$1; TARGET=$2; WORK=$3; FLAGS=${4:-}
shift 3; [ $# -gt 0 ] && shift
CC=${CC:-gcc}
export CC
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
case $TARGET in interp|c|native) ;; *) echo "std_test.sh: unknown target $TARGET" >&2; exit 2 ;; esac
if [ "$TARGET" = native ] && { [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; }; then
    echo "std tests (native target): skipped (not an aarch64 Linux host)"
    exit 0
fi
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
# every process started from here gets W_CPU_LIMIT seconds of CPU time
# (default 120): a runaway loop fails, and machine load does not count
ulimit -t "${W_CPU_LIMIT:-120}"
[ $# -gt 0 ] || set -- $(sh "$ROOT/tools/std_test_modules.sh")
for m in "$@"; do rm -f "$WORK/std_$(echo "$m" | tr / _).status"; done
printf '%s\n' "$@" | xargs -P "${JOBS:-1}" -n 1 ${W_JOB:-} sh "$ROOT/tools/std_test.sh" --one "$W1" "$TARGET" "$WORK" "$FLAGS"
status=0; n=0; ns=0; nn=0
for m in "$@"; do
    o=$WORK/std_$(echo "$m" | tr / _)
    case $(cat "$o.status" 2> /dev/null) in
    0) n=$((n + 1)) ;;
    S) ns=$((ns + 1)) ;;
    N) nn=$((nn + 1)) ;;
    *) echo "FAIL std test $m ($TARGET)"; cat "$o.out" 2> /dev/null; status=1 ;;
    esac
done
sel=
[ -n "${W_CSELECT:-}" ] && [ "$TARGET" = c ] && sel="; not selected by W_CSELECT: $nn left out, $ns compiled only"
echo "std tests ($TARGET): $n modules passed$sel"
exit $status
