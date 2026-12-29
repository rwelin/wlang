#!/bin/sh
# bootstrap/update.sh W1
#
# Regenerates bootstrap/w1.c from compiler/src and std, starting from the
# compiler W1 (normally build/bin/w1, the w1 built from the current
# bootstrap/w1.c; for a first bootstrap any w1, e.g. compiler/build/w1).
# W1's output is compiled and run again until the generated file no longer
# changes (a fixpoint: w1 built by itself reproduces itself), at most 4
# rounds.  CC (default cc) and BOOT_CFLAGS (default -O1) compile the
# intermediate compilers.
set -eu
W1=$1
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-cc}
BOOT_CFLAGS=${BOOT_CFLAGS:--O1}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wboot.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
sh "$ROOT/bootstrap/gen.sh" "$W1" "$TMP/gen1.c"
i=1
while :; do
    echo "bootstrap-update: round $i: compiling the generated w1"
    $CC -std=c89 $BOOT_CFLAGS -o "$TMP/w1-$i" "$TMP/gen$i.c" -lm
    sh "$ROOT/bootstrap/gen.sh" "$TMP/w1-$i" "$TMP/gen$((i + 1)).c"
    if cmp -s "$TMP/gen$i.c" "$TMP/gen$((i + 1)).c"; then
        break
    fi
    i=$((i + 1))
    if [ $i -gt 4 ]; then
        echo "bootstrap-update: no fixpoint after 4 rounds (w1's output is not deterministic?)" >&2
        exit 1
    fi
done
if [ -f "$ROOT/bootstrap/w1.c" ] && cmp -s "$TMP/gen$i.c" "$ROOT/bootstrap/w1.c"; then
    echo "bootstrap-update: bootstrap/w1.c is up to date"
else
    cp "$TMP/gen$i.c" "$ROOT/bootstrap/w1.c"
    echo "bootstrap-update: wrote bootstrap/w1.c ($(wc -c < "$ROOT/bootstrap/w1.c") bytes)"
fi
