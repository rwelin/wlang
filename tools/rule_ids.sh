#!/bin/sh
# List the rule identifiers of the W specification (spec §0.3).
#
#   tools/rule_ids.sh [docs/spec.md]
#
# Prints one line per identifier:  SECTION<TAB>ID<TAB>FIRST SENTENCE
# and fails (exit 1) if an identifier occurs more than once in brackets,
# or if a retired identifier or code (the first column of Appendix E) is
# retired twice, or is still a rule (in brackets) or a code of Appendix C.
# An identifier matches  \[[a-z][a-z0-9_]*(\.[a-z0-9_]+)+\]  and nothing
# else in the specification outside fenced code blocks does. Retired
# identifiers are not printed.
set -eu
spec=${1:-$(dirname "$0")/../docs/spec.md}
awk '
/^```/ { code = !code; next }
code { next }
/^## / { app = ($0 ~ /^## Appendix [CE]\./) ? substr($0, 13, 1) : "" }
/^#+ / {
    h = $0; sub(/^#+ /, "", h)
    if (h ~ /^Appendix/) { split(h, w, " "); sec = "App." w[2]; sub(/\.$/, "", sec) }
    else { split(h, w, " "); sec = w[1]; sub(/\.$/, "", sec) }
}
function once(x) { if (seen[x]++) { printf "duplicate identifier or code: %s\n", x > "/dev/stderr"; dup = 1 } }
app == "C" && /^\| E[0-9][0-9][0-9][0-9] \|/ { split($0, c, " "); once(c[2]); next }
app == "E" && /^\| (`[a-z]|E[0-9])/ { split($0, c, "|"); x = c[2]; gsub(/[ `]/, "", x); once(x); next }
{
    line = $0
    while (match(line, /\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)+\]/)) {
        id = substr(line, RSTART + 1, RLENGTH - 2)
        rest = substr(line, RSTART + RLENGTH)
        sub(/^[ *]+/, "", rest)
        text = rest
        if (match(text, /\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)+\]/)) text = substr(text, 1, RSTART - 1)
        if (match(text, /\. /)) text = substr(text, 1, RSTART)
        if (length(text) > 140) text = substr(text, 1, 137) "..."
        printf "%s\t%s\t%s\n", sec, id, text
        once(id)
        line = rest
    }
}
END { exit dup }
' "$spec"
