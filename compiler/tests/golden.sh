#!/bin/sh
# The golden tests of w1's own outputs: what the spec leaves to the
# implementation and the conformance suite therefore cannot test (the
# human diagnostic format and its notes, w1 expand, --trace-ct,
# --lint-trace, --explain-expansion, --help, finding std).
#
#   sh tests/golden.sh W1             check (exit 1 on any difference)
#   sh tests/golden.sh W1 --update    rewrite the transcripts
#
# Each tests/golden/NAME.out is a transcript, as in docs/tutorial: lines
# that begin with "$ " are shell commands, run with sh in a fresh copy of
# tests/golden with w1 on PATH; the other lines are what the commands
# write (standard output and standard error together), followed by
# "[exit status N]" when N is not 0. Only the command lines are input:
# --update rewrites the rest. Every program in tests/golden (a .w file or
# a directory) is named by a transcript.

set -u
if [ $# -lt 1 ]; then
    echo "usage: sh tests/golden.sh W1 [--update]" >&2
    exit 2
fi
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
DIR="$HERE/golden"
W1=$1
case "$W1" in /*) ;; *) W1="$(pwd)/$W1" ;; esac
UPDATE=0
if [ "${2:-}" = "--update" ]; then UPDATE=1; fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/wgold.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"
ln -s "$W1" "$TMP/bin/w1"
W_STD="$ROOT/std"
export W_STD
ulimit -t "${W_CPU_LIMIT:-120}"

fail=0
n=0
for out in "$DIR"/*.out; do
    [ -e "$out" ] || continue
    n=$((n + 1))
    grep '^\$ ' "$out" | while IFS= read -r line; do
        rm -rf "$TMP/work"
        cp -R "$DIR" "$TMP/work"
        printf '%s\n' "$line"
        (cd "$TMP/work" && PATH="$TMP/bin:$PATH" sh -c "${line#\$ }" < /dev/null > "$TMP/cmd.out" 2>&1
         echo $? > "$TMP/cmd.status")
        cat "$TMP/cmd.out"
        if [ -s "$TMP/cmd.out" ] && [ "$(tail -c 1 "$TMP/cmd.out" | od -An -c | tr -d ' ')" != '\n' ]; then
            echo
        fi
        status=$(cat "$TMP/cmd.status")
        if [ "$status" != 0 ]; then echo "[exit status $status]"; fi
    done > "$TMP/got"
    if ! cmp -s "$TMP/got" "$out"; then
        if [ $UPDATE = 1 ]; then
            cp "$TMP/got" "$out"
            echo "golden: updated $(basename "$out")"
        else
            echo "golden: $(basename "$out") differs from what its commands write:"
            diff "$out" "$TMP/got" | sed 's/^/    /'
            fail=1
        fi
    fi
done

for f in "$DIR"/*.w "$DIR"/*/; do
    [ -e "$f" ] || continue
    f=${f%/}
    name=$(basename "$f")
    if ! grep -q "^[$] .*$name" "$DIR"/*.out 2> /dev/null; then
        echo "golden: $name is not run by any transcript"
        fail=1
    fi
done

if [ $fail != 0 ]; then
    [ $UPDATE = 1 ] || echo "golden: FAILED (sh tests/golden.sh W1 --update rewrites the transcripts)"
    exit 1
fi
echo "golden: ok ($n transcripts)"
