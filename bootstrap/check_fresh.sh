#!/bin/sh
# bootstrap/check_fresh.sh W1
#
# Fails if bootstrap/w1.c is stale: if regenerating it with W1 (any w1
# built from the current compiler/src, e.g. compiler/build/w1) gives a
# different file.
set -eu
W1=$1
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wfresh.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
sh "$ROOT/bootstrap/gen.sh" "$W1" "$TMP/w1.c"
if [ ! -f "$ROOT/bootstrap/w1.c" ] || ! cmp -s "$TMP/w1.c" "$ROOT/bootstrap/w1.c"; then
    echo "bootstrap/w1.c is stale (compiler/src or std changed since it was generated):" >&2
    echo "run 'make bootstrap-update' and commit bootstrap/w1.c" >&2
    exit 1
fi
echo "bootstrap-fresh: bootstrap/w1.c matches compiler/src and std"
