#!/bin/sh
# Regenerates the candidate list of compiler/conformance-scope.txt: every
# compile-error test whose expected diagnostics are all lexical or syntax
# codes (E01xx, E02xx).  The E0001/E0002 tests in the scope file are added
# by hand (their decidability by parsing is checked per test).
cd "$(dirname "$0")/../../tests/conformance" || exit 2
{ ls */*.w; for m in */*.meta; do [ -d "${m%.meta}" ] && echo "${m%.meta}/"; done; } | sort |
while read -r t; do
    n=${t%/}; n=${n%.w}
    [ -f "$n.diag" ] || continue
    grep -qv ' E0[12][0-9][0-9]$' "$n.diag" || echo "$t"
done
