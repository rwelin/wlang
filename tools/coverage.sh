#!/bin/sh
# Conformance coverage report.
#
#   tools/coverage.sh [-v] [suite-dir]
#
# Cross-references the rule identifiers that conformance tests declare
# (their "rules:" headers, tests/conformance/README.md) with the identifiers
# of the specification (tools/rule_ids.sh), and the diagnostic codes that
# compile-error tests expect (.diag files) with the codes of spec Appendix C.
#
# Prints, per spec section: rules, [later] rules, untestable rules
# (tests/conformance/untestable.txt), covered and uncovered required rules
# (those not tagged [later], spec §0.1); then the uncovered required
# identifiers and the required codes no test expects.
# -v also lists uncovered [later] rules.
#
# Exit status 1 if a test names an identifier the specification does not
# have, if untestable.txt lists an unknown identifier or one a test
# names, if a .diag file holds a code Appendix C does not define, or if a
# test that passes on w1 names a [later] rule or expects a [later] code
# (the tag is then stale; a test passes unless XFAIL, default
# compiler/known-failures.txt, lists it for the configuration interp or
# *); otherwise 0 (coverage itself is informational).
set -eu
verbose=0
if [ "${1:-}" = -v ]; then verbose=1; shift; fi
root=$(cd "$(dirname "$0")/.." && pwd)
suite=${1:-$root/tests/conformance}
spec=$root/docs/spec.md
tmp=$(mktemp -d "${TMPDIR:-/tmp}/wcov.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

sh "$root/tools/rule_ids.sh" "$spec" > "$tmp/ids"

# status of every identifier: a rule is [later] if its section heading (or
# an enclosing one) is tagged [later], if its own text starts with
# [later], or if it is the first rule of a line that is tagged [later]
# before it ("**Exported functions [later].** [ffi.export.decl] ...");
# otherwise it is required ("req").
awk '
/^```/ { code = !code; next }
code { next }
/^#+ / {
    lvl = index($0, " ") - 1
    tag[lvl] = ($0 ~ /\[later\]/) ? "later" : ""
    for (k = lvl + 1; k < 8; k++) tag[k] = ""
    st = "req"
    for (k = 1; k <= lvl; k++) if (tag[k] != "") st = tag[k]
    next
}
{
    line = $0; first = 1
    while (match(line, /\[[a-z][a-z0-9_]*(\.[a-z0-9_]+)+\]/)) {
        id = substr(line, RSTART + 1, RLENGTH - 2)
        rest = substr(line, RSTART + RLENGTH)
        s = st
        if (rest ~ /^ *\[later\]/ || (first && substr(line, 1, RSTART - 1) ~ /\[later\]/)) s = "later"
        first = 0
        print id "\t" s
        line = rest
    }
}' "$spec" > "$tmp/status"

# identifiers declared by tests: "// rules:" lines of the header of each
# S/NAME.w, and "rules:" lines of S/NAME.meta
for f in "$suite"/*/*.w "$suite"/*/*.meta; do
    [ -f "$f" ] || continue
    awk -v f="${f#$suite/}" '
        FILENAME ~ /\.w$/ && !/^\/\// { exit }
        { s = $0; sub(/^\/\/[ \t]*/, "", s)
          if (index(s, "rules:") == 1) { n = split(substr(s, 7), a, /[ \t]+/); for (i = 1; i <= n; i++) if (a[i] != "") print a[i] "\t" f } }' "$f"
done | sort > "$tmp/declared"

cut -f2 "$tmp/ids" | sort > "$tmp/known"
status=0
cut -f1 "$tmp/declared" | sort -u > "$tmp/used"
if [ -n "$(comm -23 "$tmp/used" "$tmp/known")" ]; then
    echo "error: tests name identifiers that are not in the specification:"
    comm -23 "$tmp/used" "$tmp/known" | while read -r id; do
        printf '  %s  (%s)\n' "$id" "$(awk -v id="$id" '$1 == id { print $2 }' "$tmp/declared" | tr '\n' ' ')"
    done
    status=1
fi

unt=$suite/untestable.txt
: > "$tmp/untestable"; : > "$tmp/untcodes"
if [ -f "$unt" ]; then
    grep -v '^[[:space:]]*#' "$unt" | awk 'NF && $1 !~ /^E[0-9][0-9][0-9][0-9]$/ { print $1 }' | sort > "$tmp/untestable"
    grep -v '^[[:space:]]*#' "$unt" | awk '$1 ~ /^E[0-9][0-9][0-9][0-9]$/ { print $1 }' | sort > "$tmp/untcodes"
    bad=$(comm -23 "$tmp/untestable" "$tmp/known")
    if [ -n "$bad" ]; then
        echo "error: untestable.txt lists unknown identifiers:"; echo "$bad" | sed 's/^/  /'
        status=1
    fi
    both=$(comm -12 "$tmp/untestable" "$tmp/used")
    if [ -n "$both" ]; then
        echo "error: untestable.txt lists identifiers that a test covers:"; echo "$both" | sed 's/^/  /'
        status=1
    fi
fi

# per-section table
awk -F'\t' '
FILENAME == ARGV[1] { st[$1] = $2; next }
FILENAME == ARGV[2] { used[$1] = 1; next }
FILENAME == ARGV[3] { unt[$1] = 1; next }
{
    sec = $1; id = $2
    if (!(sec in seen)) { seen[sec] = 1; order[++ns] = sec }
    tot[sec]++
    if (st[id] == "later") { lat[sec]++; if (used[id]) latc[sec]++; next }
    req[sec]++
    if (used[id]) cov[sec]++
    else if (unt[id]) un[sec]++
    else { miss[sec]++; missing = missing "  " sec "\t" id "\n" }
}
END {
    printf "%-8s %5s %5s %5s %5s %5s %7s\n", "section", "rules", "later", "untst", "cover", "miss", "req cov"
    for (i = 1; i <= ns; i++) {
        s = order[i]
        t = req[s] - un[s]
        printf "%-8s %5d %5d %5d %5d %5d %6s\n", s, tot[s], lat[s], un[s], cov[s], miss[s], t ? sprintf("%5.1f%%", 100 * cov[s] / t) : "-"
        T += tot[s]; L += lat[s]; U += un[s]; C += cov[s]; M += miss[s]; LC += latc[s]
    }
    printf "%-8s %5d %5d %5d %5d %5d %6.1f%%\n", "total", T, L, U, C, M, (T - L - U) ? 100 * C / (T - L - U) : 0
    printf "\nrequired rules: %d; untestable: %d; testable: %d; covered: %d (%.1f%%); [later] rules covered: %d of %d\n",
        T - L, U, T - L - U, C, (T - L - U) ? 100 * C / (T - L - U) : 0, LC, L
    if (missing != "") printf "\nuncovered required rules:\n%s", missing
}' "$tmp/status" "$tmp/used" "$tmp/untestable" "$tmp/ids"

if [ $verbose = 1 ]; then
    echo; echo "uncovered [later] rules:"
    awk -F'\t' 'FILENAME == ARGV[1] { used[$1] = 1; next } $2 == "later" && !used[$1] { print "  " $1 }' "$tmp/used" "$tmp/status"
fi

# diagnostic codes: Appendix C rows "| E0123 | condition |...", [later] if
# the condition says so
awk '/^## Appendix C/ { on = 1; next } /^## Appendix D/ { on = 0 } on && /^\| E[0-9][0-9][0-9][0-9] \|/ {
    split($0, c, "|"); code = c[2]; gsub(/ /, "", code); print code "\t" ((c[3] ~ /^ *\[later\]/) ? "later" : "req") }' "$spec" | sort > "$tmp/codes"
# (a lint diagnostic has a lint name, a qualified name, instead of a code:
# diag.lint.format)
cat "$suite"/*/*.diag 2>/dev/null | awk '$NF !~ /[.]/ { print $NF }' | sort -u > "$tmp/usedcodes"
cut -f1 "$tmp/codes" > "$tmp/allcodes"
badc=$(comm -23 "$tmp/usedcodes" "$tmp/allcodes")
if [ -n "$badc" ]; then
    echo "error: .diag files expect codes that Appendix C does not define:"; echo "$badc" | sed 's/^/  /'
    status=1
fi
badu=$(comm -23 "$tmp/untcodes" "$tmp/allcodes")
if [ -n "$badu" ]; then
    echo "error: untestable.txt lists codes that Appendix C does not define:"; echo "$badu" | sed 's/^/  /'
    status=1
fi

# [later] rules and codes checked by tests that pass on w1
xfail=${XFAIL-$root/compiler/known-failures.txt}
: > "$tmp/xfail"
[ -f "$xfail" ] && awk '$1 == "*" || $1 == "interp" { print $2 }' "$xfail" > "$tmp/xfail"
for d in "$suite"/*/*.diag; do
    [ -f "$d" ] && awk -v f="${d#$suite/}" '$NF !~ /[.]/ { print $NF "\t" f }' "$d"
done > "$tmp/diagcodes"
awk -F'\t' 'FILENAME != ARGV[3] { if ($2 == "later") l[$1] = 1; next } l[$1] { print $2 "\t" $1 }' \
    "$tmp/status" "$tmp/codes" "$tmp/declared" > "$tmp/latertests"
awk -F'\t' 'FILENAME == ARGV[1] { if ($2 == "later") l[$1] = 1; next } l[$1] { print $2 "\t" $1 }' \
    "$tmp/codes" "$tmp/diagcodes" >> "$tmp/latertests"
stale=$(sort -u "$tmp/latertests" | while IFS='	' read -r f id; do
    t=${f%.*}; if [ -f "$suite/$t.w" ]; then t=$t.w; else t=$t/; fi
    grep -qxF "$t" "$tmp/xfail" || echo "  $t  $id"
done)
if [ -n "$stale" ]; then
    echo "error: tests that pass on w1 check [later] rules or codes (remove the tag, or list the test in ${xfail#$root/}):"
    echo "$stale"
    status=1
fi

awk -F'\t' 'FILENAME == ARGV[1] { u[$1] = 1; next } FILENAME == ARGV[2] { x[$1] = 1; next }
    { if ($2 == "later") { L++; if (u[$1]) LC++; next } V++
      if (u[$1]) C++; else if (x[$1]) { X++; xl = xl " " $1 } else miss = miss " " $1 }
    END { printf "\ndiagnostic codes: required %d, untestable %d, expected by some test %d (%.1f%% of testable); [later] %d, tested %d\n", V, X, C, V - X ? 100 * C / (V - X) : 0, L, LC
          if (xl != "") print "required untestable codes:" xl
          if (miss != "") print "required codes no test expects:" miss }' "$tmp/usedcodes" "$tmp/untcodes" "$tmp/codes"
nt=$(for m in "$suite"/*/*.w "$suite"/*/*.meta; do
    case $m in *.meta) [ -d "${m%.meta}" ] && echo "$m" ;; *) [ -f "$m" ] && echo "$m" ;; esac
done | wc -l)
echo "tests: $nt"
exit $status
