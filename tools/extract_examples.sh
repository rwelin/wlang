#!/bin/sh
# Extracts the examples of spec section 22 into tests/conformance/22-examples/spec/.
#
# usage: tools/extract_examples.sh           write the extracted copies
#        tools/extract_examples.sh --check   check that the checked-in copies
#                                            are up to date and that the tests
#                                            naming them begin with them
#
# In docs/spec.md, every code block of section 22 is preceded by a line
#     <!-- example: NAME -->
# naming its copy (NAME is a file name, e.g. 22_4.w). The copy holds the
# lines between the fences, verbatim.
#
# A conformance test that runs an example names it in its header
# ("// example: NAME", or "example: NAME" in a .meta file); the check
# requires its body -- everything after the leading // header lines --
# to begin with the example's text, byte for byte. Every [v0] example
# (one whose ### heading is tagged [v0]) must be named by at least one test.
#
# Exit status: 0 on success, 1 on any mismatch.

set -u
root=$(cd "$(dirname "$0")/.." && pwd)
spec=$root/docs/spec.md
suite=$root/tests/conformance
dest=$suite/22-examples/spec
check=0
[ "${1:-}" = --check ] && check=1

tmp=$(mktemp -d "${TMPDIR:-/tmp}/wex.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT INT TERM
mkdir "$tmp/ex"

# extract: writes $tmp/ex/NAME and lists "NAME v0|later" in $tmp/list
awk -v dir="$tmp/ex" -v list="$tmp/list" '
/^### 22\./ { tag = ($0 ~ /\[later\]/) ? "later" : "v0" }
/^<!-- example: [A-Za-z0-9_.-]+ -->$/ { name = $3; want = 1; next }
want && /^```/ { want = 0; out = dir "/" name; printf "" > out; inblock = 1; print name " " tag > list; next }
want { printf "%s:%d: example marker not followed by a code block\n", FILENAME, NR > "/dev/stderr"; bad = 1; want = 0 }
inblock && /^```/ { inblock = 0; close(out); next }
inblock { print > out }
END { if (inblock) { print "unterminated example block" > "/dev/stderr"; bad = 1 } exit bad }
' "$spec" || exit 1
[ -s "$tmp/list" ] || { echo "extract_examples: no example markers in $spec" >&2; exit 1; }

if [ $check = 0 ]; then
    mkdir -p "$dest"
    rm -f "$dest"/*
    cp "$tmp/ex"/* "$dest/"
    echo "extracted $(wc -l < "$tmp/list" | tr -d ' ') examples to ${dest#$root/}"
    exit 0
fi

status=0
# 1. checked-in copies are exactly the extracted text, and nothing else
while read -r name tag; do
    if [ ! -f "$dest/$name" ]; then
        echo "examples: missing copy 22-examples/spec/$name (run tools/extract_examples.sh)"; status=1
    elif ! cmp -s "$tmp/ex/$name" "$dest/$name"; then
        echo "examples: 22-examples/spec/$name differs from spec section 22 (run tools/extract_examples.sh)"; status=1
    fi
done < "$tmp/list"
for f in "$dest"/*; do
    [ -f "$f" ] || continue
    n=$(basename "$f")
    grep -q "^$n " "$tmp/list" || { echo "examples: 22-examples/spec/$n has no example in the spec"; status=1; }
done

# 2. tests naming an example begin with it
: > "$tmp/named"
for t in "$suite"/*/*.w "$suite"/*/*.meta; do
    [ -f "$t" ] || continue
    case $t in */spec/*) continue ;; esac
    case $t in
    *.meta) names=$(awk '/^example:/ { sub(/^example:[ \t]*/, ""); print }' "$t")
            src=${t%.meta}.w; [ -f "$src" ] || continue ;;
    *)      [ -f "${t%.w}.meta" ] && continue
            names=$(awk '!/^\/\// { exit } /^\/\/ example:/ { sub(/^\/\/ example:[ \t]*/, ""); print }' "$t")
            src=$t ;;
    esac
    for n in $names; do
        echo "$n" >> "$tmp/named"
        rel=${src#$suite/}
        if [ ! -f "$tmp/ex/$n" ]; then
            echo "examples: $rel names unknown example $n"; status=1; continue
        fi
        awk 'body || !/^\/\// { body = 1; print }' "$src" > "$tmp/body"
        lines=$(wc -l < "$tmp/ex/$n")
        if ! head -n "$lines" "$tmp/body" | cmp -s - "$tmp/ex/$n"; then
            echo "examples: $rel does not begin with example $n"; status=1
        fi
    done
done
while read -r name tag; do
    [ "$tag" = v0 ] || continue
    grep -qx "$name" "$tmp/named" || { echo "examples: no test runs [v0] example $name"; status=1; }
done < "$tmp/list"

[ $status = 0 ] && echo "examples: $(wc -l < "$tmp/list" | tr -d ' ') examples match the spec"
exit $status
