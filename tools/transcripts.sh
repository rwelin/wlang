#!/bin/sh
# Checks transcripts: the golden tests of compiler/tests/golden (make
# golden) and the tutorial's examples (docs/tutorial/check.sh).
#
#   tools/transcripts.sh [--update] LABEL W1 DIR...
#
# Each DIR/X.out is a transcript: lines that begin with "$ " are shell
# commands, run with sh in a fresh copy of DIR with W1 on PATH as w1 and
# the repository's std (W_STD); the other lines are what the commands
# write (standard output and standard error together), followed by
# "[exit status N]" when N is not 0. Only the command lines are input:
# --update rewrites the rest. Every program in a DIR (a .w file or a
# directory) must be named by one of DIR's transcripts, so that each is at
# least compiled. Messages begin with LABEL; a transcript is named
# DIRNAME/X.out (DIRNAME: the last component of DIR). Exit status 1 if a
# transcript differs (without --update) or a program is not named.
set -u
UPDATE=0
if [ "${1:-}" = --update ]; then UPDATE=1; shift; fi
if [ $# -lt 3 ]; then
    echo "usage: tools/transcripts.sh [--update] LABEL W1 DIR..." >&2
    exit 2
fi
LABEL=$1; W1=$2; shift 2
ROOT=$(cd "$(dirname "$0")/.." && pwd)
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
if [ ! -x "$W1" ]; then
    echo "$LABEL: no w1 at $W1" >&2
    exit 2
fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wtx.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"
ln -s "$W1" "$TMP/bin/w1"
W_STD=$ROOT/std
export W_STD
# every process started from here gets W_CPU_LIMIT seconds of CPU time
# (default 120): a runaway loop fails, and machine load does not count
ulimit -t "${W_CPU_LIMIT:-120}"

# run_transcript DIR FILE: writes what FILE's commands give to stdout
run_transcript() {
    grep '^\$ ' "$2" | while IFS= read -r line; do
        rm -rf "$TMP/work"
        cp -R "$1" "$TMP/work"
        printf '%s\n' "$line"
        (cd "$TMP/work" && PATH="$TMP/bin:$PATH" sh -c "${line#\$ }" < /dev/null > "$TMP/cmd.out" 2>&1
         echo $? > "$TMP/cmd.status")
        cat "$TMP/cmd.out"
        # a missing final newline would join the next line
        if [ -s "$TMP/cmd.out" ] && [ "$(tail -c 1 "$TMP/cmd.out" | od -An -c | tr -d ' ')" != '\n' ]; then
            echo
        fi
        status=$(cat "$TMP/cmd.status")
        if [ "$status" != 0 ]; then echo "[exit status $status]"; fi
    done
}

fail=0
n=0
for dir in "$@"; do
    dir=$(cd "$dir" && pwd)
    dn=$(basename "$dir")
    for out in "$dir"/*.out; do
        [ -e "$out" ] || continue
        n=$((n + 1))
        rel=$dn/$(basename "$out")
        run_transcript "$dir" "$out" > "$TMP/got"
        cmp -s "$TMP/got" "$out" && continue
        if [ $UPDATE = 1 ]; then
            cp "$TMP/got" "$out"
            echo "$LABEL: updated $rel"
        else
            echo "$LABEL: $rel differs from what its commands write:"
            diff "$out" "$TMP/got" | sed 's/^/    /'
            fail=1
        fi
    done
    # every program is named (as a word) by a command of a transcript
    cat "$dir"/*.out 2> /dev/null | grep '^\$ ' > "$TMP/cmds"
    for f in "$dir"/*.w "$dir"/*/; do
        [ -e "$f" ] || continue
        f=${f%/}
        if ! grep -qwF "$(basename "$f")" "$TMP/cmds"; then
            echo "$LABEL: $dn/$(basename "$f") is not run by any transcript of $dn"
            fail=1
        fi
    done
done
if [ $fail != 0 ]; then
    [ $UPDATE = 1 ] || echo "$LABEL: FAILED (--update rewrites the transcripts)"
    exit 1
fi
echo "$LABEL: ok ($n transcripts)"
