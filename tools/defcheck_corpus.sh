#!/bin/sh
# The corpus run of the definition check (docs/plans/ct-functions.md §6;
# the record is docs/tech-debt.md TD-C40): `w1 check --lib
# --diag-format=codes` over every std module, w1's sources and every
# conformance program, with a compiler without the definition check (OLD)
# and one with it (NEW); then the diagnostics that NEW adds or drops, for
# the classification by hand, and the timing.
#
#   tools/defcheck_corpus.sh OLD NEW OUT
#
# A heavy run: take the shared lock around it. Writes
#   OUT/std/M        the program that imports std module M
#   OUT/raw/NAME.old, .new   each program's diagnostics (.status: exit status)
#   OUT/added        the distinct diagnostics only NEW reports: COUNT
#                    PROGRAM DIAGNOSTIC, where COUNT is the number of
#                    programs that report it and PROGRAM the first of them
#   OUT/dropped      the same for the diagnostics only OLD reports (the
#                    instantiations of erroneous generics are not checked)
#   OUT/status       the programs whose exit status changes
#   OUT/targets      the timing targets (plan §4: under 5% of check time for
#                    w1, under 15% for a small program): the medians over 7
#                    runs of the check time of OLD and NEW
# and prints the tally and the targets.
set -u
if [ $# -ne 3 ]; then
    echo "usage: $0 OLD NEW OUT" >&2
    exit 2
fi
OLD=$1
NEW=$2
OUT=$3
case $OLD in /*) ;; *) OLD=$(pwd)/$OLD ;; esac
case $NEW in /*) ;; *) NEW=$(pwd)/$NEW ;; esac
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

# each program with both compilers (stdout is dropped: the compilers
# differ only in their diagnostics)
: > "$OUT/status"
while read -r name path; do
    raw="$OUT/raw/$(echo "$name" | tr '/:' '__')"
    for v in old new; do
        w=$OLD
        [ $v = new ] && w=$NEW
        "$w" check --lib --diag-format=codes "$path" > /dev/null 2> "$raw.$v"
        echo $? > "$raw.$v.status"
    done
    if ! cmp -s "$raw.old.status" "$raw.new.status"; then
        echo "$name: status $(cat "$raw.old.status") -> $(cat "$raw.new.status")" >> "$OUT/status"
    fi
    echo "$name $raw"
done < "$OUT/programs" > "$OUT/rawlist"

# the diagnostics only one compiler reports (DIAGNOSTIC TAB PROGRAM),
# distinct, with their counts
only() {
    while read -r name raw; do
        LC_ALL=C sort -u "$raw.$1" > "$raw.$1.s"
        LC_ALL=C sort -u "$raw.$2" > "$raw.$2.s"
        LC_ALL=C comm -23 "$raw.$1.s" "$raw.$2.s" | sed "s|\$|	$name|"
    done < "$OUT/rawlist" | LC_ALL=C sort | awk -F '\t' '
        $1 != last { if (NR > 1) print n, first, last; last = $1; n = 0; first = $2 }
        { n++ }
        END { if (NR > 0) print n, first, last }'
}
only new old > "$OUT/added"
only old new > "$OUT/dropped"

echo "programs: $(wc -l < "$OUT/programs")"
echo "distinct diagnostics added: $(wc -l < "$OUT/added"), dropped: $(wc -l < "$OUT/dropped")"
echo "exit status changed: $(wc -l < "$OUT/status")"

median() { LC_ALL=C sort -n | awk '{ v[NR] = $1 } END { print v[int((NR + 1) / 2)] }'; }
for path in compiler/src tests/conformance/22-examples/hello.w tests/conformance/22-examples/stack_generic.w; do
    rm -f "$OUT/t.old" "$OUT/t.new"
    for i in 1 2 3 4 5 6 7; do
        for v in old new; do
            w=$OLD
            [ $v = new ] && w=$NEW
            "$w" check --stats "$path" 2> /dev/null | sed -n 's/^check   \([0-9.]*\) ms.*/\1/p' >> "$OUT/t.$v"
        done
    done
    o=$(median < "$OUT/t.old")
    n=$(median < "$OUT/t.new")
    echo "$path: check $o ms without, $n ms with the definition check ($(awk -v o="$o" -v n="$n" 'BEGIN { if (o > 0) printf "%+.1f", (n - o) * 100 / o; else print "-" }')%)"
done > "$OUT/targets"
rm -f "$OUT/t.old" "$OUT/t.new"
cat "$OUT/targets"
