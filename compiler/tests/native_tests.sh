#!/bin/sh
# The native target of w1 (milestone 7a, docs/native-aarch64.md): the whole
# conformance suite with W_BACKEND=native, the std tests and the compiler's
# own tests as native executables, and the rejection of #foreign.
#
#   compiler/tests/native_tests.sh <w1> <workdir>
#
# Only on an aarch64 Linux host (elsewhere it reports a skip).
set -u
W1=$1; WORK=$2
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; then
    echo "native tests: skipped (not an aarch64 Linux host)"
    exit 0
fi
status=0
W_BACKEND=native XFAIL=/dev/null XFAIL_NATIVE=$HERE/conformance-known-failures-native.txt JOBS=${JOBS:-4} \
    sh "$HERE/../tests/conformance/run.sh" "$W1" || status=1

# every std module with test blocks
for m in $(grep -l '^test "' "$HERE"/../std/*/*.w | sed 's|.*/std/||; s|/.*||' | sort -u); do
    if "$W1" build --target=linux-aarch64 --test -o "$WORK/std_$m" "$HERE/../std/$m" &&
       "$WORK/std_$m" > "$WORK/std_$m.out" 2>&1; then :; else
        echo "FAIL std test $m (native target)"; cat "$WORK/std_$m.out" 2>/dev/null; status=1
    fi
done
echo "std tests (native target): done"
if (cd "$HERE/src" && "$W1" build --target=linux-aarch64 --test --all -o "$WORK/unit" .) &&
   (cd "$HERE/src" && "$WORK/unit") > "$WORK/unit.out" 2>&1; then
    echo "compiler unit tests (native target): $(tail -1 "$WORK/unit.out")"
else
    echo "FAIL compiler unit tests (native target)"; tail -20 "$WORK/unit.out" 2>/dev/null; status=1
fi

# mem.target.native_foreign: a clear message, status 1, no output file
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
exit $status
