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
# repository's (W_STD=std).
#
# Transcripts. Each examples/NN-name/X.out is a transcript, run by
# tools/transcripts.sh in a fresh copy of the chapter's example directory:
# lines that begin with "$ " are shell commands, the other lines are what
# they write (standard output and standard error together), followed by
# "[exit status N]" when N is not 0. Only the command lines are input:
# --update rewrites the rest. Every .w file directly in a chapter
# directory, and every program directory, is named in one of the
# chapter's transcripts, so every example is at least compiled.
#
# Markdown. A line <!-- example: NN-name/X.w --> must be followed by a
# fenced block whose content is that file; <!-- output: NN-name/X.out -->
# by a fenced block whose content is that transcript.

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

fail=0
up=
[ $UPDATE = 1 ] && up=--update
sh "$ROOT/tools/transcripts.sh" $up tutorial-check "$W1" "$EX"/*/ || fail=1

TMP=$(mktemp -d "${TMPDIR:-/tmp}/wtut.XXXXXX")
export TMP
trap 'rm -rf "$TMP"' EXIT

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
echo "tutorial-check: ok (the Markdown shows the examples and transcripts)"
