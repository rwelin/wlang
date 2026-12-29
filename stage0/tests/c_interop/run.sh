#!/bin/sh
# C interop check of the c target: builds layout.w with `w build
# --target=c`, compiles it together with harness.c (strict C89, both
# 64-bit modes) and compares the output.
#
#   tests/c_interop/run.sh <w-binary> <tmpdir>
set -u
W=$1
TMP=$2
CC=${CC:-cc}
mkdir -p "$TMP"
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
cd "$(dirname "$0")" || exit 2
want="check 0 sum 3.25 make -8 1.5 rec -4999999880"
fail=0
"$W" build --target=c -o "$TMP/layout.c" layout.w || exit 1
for mode in "" -DW_EMULATE_I64; do
    if ! $CC -std=c89 -pedantic-errors -Wall -Wextra -Werror ${CFLAGS_EXTRA:--O2} $mode -o "$TMP/layout" "$TMP/layout.c" harness.c -lm; then
        echo "FAIL c_interop ($mode): C build failed"; fail=1; continue
    fi
    got=$("$TMP/layout")
    if [ "$got" != "$want" ]; then
        echo "FAIL c_interop ($mode): got '$got', want '$want'"; fail=1
    fi
done
[ $fail = 0 ] && echo "c interop tests passed"
exit $fail
