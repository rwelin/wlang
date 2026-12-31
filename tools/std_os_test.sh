#!/bin/sh
# Runs the programs of tests/std (std on the real runtime: tests/std/README.md)
# with w1 on one target, each in an empty working directory, and compares
# their standard output with NAME.stdout (exit status 0 expected).
#
#   tools/std_os_test.sh <w1> interp|c|native <workdir> [<cflags>]
#
# c: compiled with $CC (default gcc) -std=c89 -pedantic-errors <cflags> -lm.
# native: only on an aarch64 Linux host (elsewhere it reports a skip).
set -u
W1=$1; TARGET=$2; WORK=$3; FLAGS=${4:-}
CC=${CC:-gcc}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
if [ "$TARGET" = native ] && { [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; }; then
    echo "std os tests (native target): skipped (not an aarch64 Linux host)"
    exit 0
fi
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
# every process started from here gets W_CPU_LIMIT seconds of CPU time
# (as tools/std_test.sh)
ulimit -t "${W_CPU_LIMIT:-120}"
status=0
n=0
for t in "$ROOT"/tests/std/*/*.w; do
    rel=${t#"$ROOT"/tests/std/}
    name=$(echo "${rel%.w}" | tr / _)
    d=$WORK/os_$name
    rm -rf "$d"; mkdir -p "$d"
    o=$d/out
    case $TARGET in
    interp) (cd "$d" && "$W1" run "$t") > "$o" 2> "$d/err" ;;
    c)      (cd "$d" && "$W1" build --target=c -o prog.c "$t") > "$d/err" 2>&1 &&
                $CC -std=c89 -pedantic-errors $FLAGS -o "$d/prog" "$d/prog.c" -lm >> "$d/err" 2>&1 &&
                (cd "$d" && ./prog) > "$o" 2>> "$d/err" ;;
    native) (cd "$d" && "$W1" build --target=linux-aarch64 -o prog "$t") > "$d/err" 2>&1 &&
                (cd "$d" && ./prog) > "$o" 2>> "$d/err" ;;
    *)      echo "std_os_test.sh: unknown target $TARGET" >&2; exit 2 ;;
    esac
    if [ $? = 0 ] && cmp -s "${t%.w}.stdout" "$o"; then n=$((n + 1)); else
        echo "FAIL std os test $rel ($TARGET)"; diff "${t%.w}.stdout" "$o" | head -20; head -20 "$d/err"; status=1
    fi
done
echo "std os tests ($TARGET): $n programs passed"
exit $status
