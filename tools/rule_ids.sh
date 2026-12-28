#!/bin/sh
# List the rule identifiers of the W specification (spec §0.3).
#
#   tools/rule_ids.sh [docs/spec.md]
#
# Prints one line per identifier:  SECTION<TAB>ID<TAB>FIRST SENTENCE
# and fails (exit 1) if an identifier occurs more than once in brackets.
# An identifier matches  \[[a-z][a-z0-9_]*(\.[a-z0-9_]+){2,}\]  and nothing
# else in the specification does.
set -eu
spec=${1:-$(dirname "$0")/../docs/spec.md}
awk '
/^```/ { code = !code; next }
code { next }
/^#+ / {
    h = $0; sub(/^#+ /, "", h)
    if (h ~ /^Appendix/) { split(h, w, " "); sec = "App." w[2]; sub(/\.$/, "", sec) }
    else { split(h, w, " "); sec = w[1]; sub(/\.$/, "", sec) }
}
{
    line = $0
    while (match(line, /\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)(\.[a-z0-9_]+)+\]/)) {
        id = substr(line, RSTART + 1, RLENGTH - 2)
        rest = substr(line, RSTART + RLENGTH)
        sub(/^[ *]+/, "", rest)
        text = rest
        if (match(text, /\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)(\.[a-z0-9_]+)+\]/)) text = substr(text, 1, RSTART - 1)
        if (match(text, /\. /)) text = substr(text, 1, RSTART)
        if (length(text) > 140) text = substr(text, 1, 137) "..."
        printf "%s\t%s\t%s\n", sec, id, text
        if (seen[id]++) { printf "duplicate identifier: %s\n", id > "/dev/stderr"; dup = 1 }
        line = rest
    }
}
END { exit dup }
' "$spec"
