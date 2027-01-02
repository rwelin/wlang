#!/bin/sh
# The corpus run of the definition check, report-only (docs/plans/
# ct-functions.md §5.3 M2a and item I16): `w1 check --lib
# --def-check=report` over every std module, w1's sources and every
# conformance program, each compared with a run without the flag; then
# the reports deduplicated, with the automatic steps of the classification
# (§6), and the timing. Exit status 1 if the flag changes anything but the
# report lines of a program.
#
#   tools/defcheck_corpus.sh W1 OUT
#
# A heavy run: take the shared lock around it. Writes
#   OUT/std/M        the program that imports std module M
#   OUT/raw/NAME     each program's output with the flag (.err: stderr,
#                    .status: exit status; .off*: the same without the flag)
#   OUT/reports      the distinct reports, sorted: CLASS COUNT PROGRAM REPORT,
#                    where COUNT is the number of programs that print it,
#                    PROGRAM the first of them, and CLASS
#                    is "unknown" (step 1: it names an unknown type, or its
#                    expected type is pending: a w1 bug), "latent" (step 2:
#                    both pending sets are empty) or "open" (steps 3 and 4:
#                    a witness is looked for by hand)
#   OUT/differs      the programs whose stderr, exit status or other stdout
#                    the flag changes (a crash, say): the run fails if any
#   OUT/targets      the timing targets: for w1 and two small programs, the
#                    medians over 7 runs of the check time without the flag,
#                    with it, and of the definition checks' own time
# and prints the tally and the targets.
set -u
if [ $# -ne 2 ]; then
    echo "usage: $0 W1 OUT" >&2
    exit 2
fi
W=$1
OUT=$2
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
case $OUT in /*) ;; *) OUT=$(pwd)/$OUT ;; esac
cd "$(dirname "$0")/.." || exit 2
rm -rf "$OUT"
mkdir -p "$OUT/raw"

# the programs: NAME PATH
{
    # each std module through a program that imports it (its display
    # paths and names are then those of std)
    find std -type d | LC_ALL=C sort | while read -r d; do
        ls "$d"/*.w > /dev/null 2>&1 || continue
        p="$OUT/std/$(echo "$d" | tr '/' '_')"
        mkdir -p "$p"
        echo "m :: import \"$d\"" > "$p/main.w"
        echo "$d $p"
    done
    echo "w1 compiler/src"
    for f in tests/conformance/*/*.w; do echo "conf:$f $f"; done
    for m in tests/conformance/*/*.meta; do
        d=${m%.meta}
        [ -d "$d" ] && echo "conf:$d $d"
    done
} > "$OUT/programs"

# each program twice, without and with the flag: the flag may add report
# lines to stdout and nothing else (the same stderr, the same exit status)
: > "$OUT/differs"
while read -r name path; do
    raw="$OUT/raw/$(echo "$name" | tr '/:' '__')"
    "$W" check --lib "$path" > "$raw.off" 2> "$raw.off.err"
    echo $? > "$raw.off.status"
    "$W" check --lib --def-check=report "$path" > "$raw" 2> "$raw.err"
    echo $? > "$raw.status"
    grep -Ev '^[^ ]+:[0-9]+:[0-9]+: E[0-9]{4}: .*: pending=' "$raw" > "$raw.rest"
    if ! cmp -s "$raw.status" "$raw.off.status" || ! cmp -s "$raw.err" "$raw.off.err" || ! cmp -s "$raw.rest" "$raw.off"; then
        echo "$name: status $(cat "$raw.off.status") -> $(cat "$raw.status")" >> "$OUT/differs"
    fi
    echo "$name $raw"
done < "$OUT/programs" > "$OUT/rawlist"

# the reports, with the programs that print them (REPORT TAB PROGRAM)
while read -r name raw; do
    grep -E '^[^ ]+:[0-9]+:[0-9]+: E[0-9]{4}: .*: pending=' "$raw" | LC_ALL=C sort -u | sed "s|\$|	$name|"
done < "$OUT/rawlist" | LC_ALL=C sort | awk -F '\t' '
    $1 != last { if (NR > 1) out(); last = $1; n = 0; first = $2 }
    { n++ }
    END { if (NR > 0) out() }
    function out(  c) {
        if (last ~ /<unknown>/ || last !~ /: expected-pending=\{\}: /) c = "unknown"
        else if (last ~ /: pending=\{\}: /) c = "latent"
        else c = "open"
        print c, n, first, last
    }' | LC_ALL=C sort > "$OUT/reports"


echo "programs: $(wc -l < "$OUT/programs")"
echo "distinct reports: $(wc -l < "$OUT/reports")"
for c in unknown latent open; do
    echo "  $c: $(grep -c "^$c " "$OUT/reports")"
done

# the timing targets (plan §4: under 5% of check time for w1, under 15% for
# a small program): medians of 7 runs
median() { LC_ALL=C sort -n | awk '{ v[NR] = $1 } END { print v[int((NR + 1) / 2)] }'; }
for path in compiler/src tests/conformance/22-examples/hello.w tests/conformance/22-examples/stack_generic.w; do
    rm -f "$OUT/t.off" "$OUT/t.on" "$OUT/t.dc"
    for i in 1 2 3 4 5 6 7; do
        "$W" check --stats "$path" 2> /dev/null | sed -n 's/^check   \([0-9]*\) ms.*/\1/p' >> "$OUT/t.off"
        "$W" check --stats --def-check=report "$path" 2> /dev/null > "$OUT/t.run"
        sed -n 's/^check   \([0-9]*\) ms.*/\1/p' "$OUT/t.run" >> "$OUT/t.on"
        sed -n 's/^check: definition checks \([0-9]*\) us.*/\1/p' "$OUT/t.run" >> "$OUT/t.dc"
    done
    off=$(median < "$OUT/t.off")
    on=$(median < "$OUT/t.on")
    dc=$(median < "$OUT/t.dc")
    echo "$path: check $off ms, with the flag $on ms, definition checks $dc us ($(awk -v d="$dc" -v o="$off" 'BEGIN { if (o > 0) printf "%.1f", d / 10 / o; else print "-" }')% of check)"
done > "$OUT/targets"
rm -f "$OUT/t.off" "$OUT/t.on" "$OUT/t.dc" "$OUT/t.run"
cat "$OUT/targets"
if [ -s "$OUT/differs" ]; then
    echo "the flag changes the outcome of $(wc -l < "$OUT/differs") programs:"
    cat "$OUT/differs"
    exit 1
fi
