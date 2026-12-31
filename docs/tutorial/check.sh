#!/bin/sh
# Checks the tutorial: every example runs as its transcript says, and the
# Markdown shows exactly the example files and transcripts.
#
#   sh docs/tutorial/check.sh            check (exit 1 on any difference)
#   sh docs/tutorial/check.sh --update   rewrite the transcripts and the
#                                        blocks in the Markdown from the
#                                        examples
#
# w1 is $W1, else compiler/build/w1, else build/bin/w1; std is the
# repository's (W_STD=std, as for docs/tour).
#
# Transcripts. Each examples/NN-name/X.out is a transcript: lines that
# begin with "$ " are shell commands, run with sh in a fresh copy of the
# chapter's example directory, with w1 on PATH; the other lines are what
# the commands write (standard output and standard error together),
# followed by "[exit status N]" when N is not 0. Only the command lines are
# input: --update rewrites the rest.
#
# Markdown. A line <!-- example: NN-name/X.w --> must be followed by a
# fenced block whose content is that file; <!-- output: NN-name/X.out -->
# by a fenced block whose content is that transcript.
#
# Every .w file directly in a chapter directory is named in one of the
# chapter's transcripts, and so is every program directory, so every
# example is at least compiled.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
EX="$HERE/examples"
UPDATE=0
if [ "${1:-}" = "--update" ]; then UPDATE=1; fi

W1=${W1:-}
if [ -z "$W1" ]; then
    if [ -x "$ROOT/compiler/build/w1" ]; then W1="$ROOT/compiler/build/w1"
    else W1="$ROOT/build/bin/w1"; fi
fi
case "$W1" in /*) ;; *) W1="$(pwd)/$W1" ;; esac
if [ ! -x "$W1" ]; then
    echo "tutorial-check: no w1 at $W1 (run 'make bootstrap' or set W1)" >&2
    exit 2
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/wtut.XXXXXX")
export TMP
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"
ln -s "$W1" "$TMP/bin/w1"
W_STD="$ROOT/std"
export W_STD

# every process started from here gets W_CPU_LIMIT seconds of CPU time
# (default 120): a runaway loop fails, and machine load does not count
ulimit -t "${W_CPU_LIMIT:-120}"
fail=0
nout=0

# run_transcript FILE: writes the transcript FILE's commands give to stdout
run_transcript() {
    chap=$(dirname "$1")
    grep '^\$ ' "$1" | while IFS= read -r line; do
        cmd=${line#\$ }
        rm -rf "$TMP/work"
        cp -R "$chap" "$TMP/work"
        printf '%s\n' "$line"
        (cd "$TMP/work" && PATH="$TMP/bin:$PATH" sh -c "$cmd" < /dev/null > "$TMP/cmd.out" 2>&1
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

for out in "$EX"/*/*.out; do
    [ -e "$out" ] || continue
    nout=$((nout + 1))
    rel=${out#$EX/}
    run_transcript "$out" > "$TMP/got"
    if ! cmp -s "$TMP/got" "$out"; then
        if [ $UPDATE = 1 ]; then
            cp "$TMP/got" "$out"
            echo "tutorial-check: updated $rel"
        else
            echo "tutorial-check: $rel differs from what its commands write:"
            diff "$out" "$TMP/got" | sed 's/^/    /'
            fail=1
        fi
    fi
done

# every example is used by a transcript of its chapter
for chap in "$EX"/*/; do
    chap=${chap%/}
    for f in "$chap"/*.w "$chap"/*/; do
        [ -e "$f" ] || continue
        f=${f%/}
        name=$(basename "$f")
        if ! grep -q "^[$] .*$name" "$chap"/*.out 2> /dev/null; then
            echo "tutorial-check: ${f#$EX/} is not run by any transcript of its chapter"
            fail=1
        fi
    done
done

# the Markdown blocks after the markers
for md in "$HERE"/*.md; do
    [ -e "$md" ] || continue
    awk -v ex="$EX" -v md="$(basename "$md")" '
        function slurp(path,   s, l) {
            s = ""
            while ((getline l < path) > 0) s = s l "\n"
            close(path)
            return s
        }
        {
            lines[++n] = $0
        }
        END {
            bad = 0
            out = ""
            i = 1
            while (i <= n) {
                line = lines[i]
                out = out line "\n"
                if (match(line, /^<!-- (example|output): [^ ]+ -->$/)) {
                    split(line, parts, " ")
                    path = ex "/" parts[3]
                    if ((getline probe < path) < 0) {
                        printf "tutorial-check: %s:%d: no file examples/%s\n", md, i, parts[3]
                        bad = 1; i++; continue
                    }
                    close(path)
                    want = slurp(path)
                    if (i + 1 > n || lines[i + 1] !~ /^```/) {
                        printf "tutorial-check: %s:%d: no code block after the marker\n", md, i
                        bad = 1; i++; continue
                    }
                    fence = lines[i + 1]
                    j = i + 2
                    got = ""
                    while (j <= n && lines[j] != "```") { got = got lines[j] "\n"; j++ }
                    if (got != want) {
                        printf "tutorial-check: %s:%d: the block differs from examples/%s\n", md, i, parts[3]
                        bad = 1
                    }
                    out = out fence "\n" want "```\n"
                    i = j + 1
                    continue
                }
                i++
            }
            printf "%s", out > (ENVIRON["TMP"] "/md")
            exit bad
        }' "$md" > "$TMP/md.log"
    st=$?
    if [ $UPDATE = 1 ]; then
        if ! cmp -s "$TMP/md" "$md"; then
            cp "$TMP/md" "$md"
            echo "tutorial-check: updated $(basename "$md")"
        fi
        grep 'no file\|no code block' "$TMP/md.log" && fail=1
    elif [ $st != 0 ]; then
        cat "$TMP/md.log"
        fail=1
    fi
done

if [ $fail != 0 ]; then
    [ $UPDATE = 1 ] || echo "tutorial-check: FAILED (sh docs/tutorial/check.sh --update rewrites the transcripts and blocks)"
    exit 1
fi
echo "tutorial-check: ok ($nout transcripts)"
