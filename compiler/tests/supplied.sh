#!/bin/sh
# Fails unless the functions of std tagged `#tag raw.supplied` are exactly
# those of the compiler's table check.SUPPLIED (src/check/supplied.w).
#
#   compiler/tests/supplied.sh
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
STD=$HERE/../std
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wsupplied.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
sed -n 's/^ *\.{ module = "\([a-z/]*\)", name = "\([a-z_]*\)".*/\1.\2/p' "$HERE/src/check/supplied.w" |
    LC_ALL=C sort > "$TMP/table"
(cd "$STD/.." && grep -rl --include='*.w' '^#tag \(raw\.\)\{0,1\}supplied$' std) | while read -r f; do
    m=${f%/*}
    awk -v m="$m" 'tag { sub(/^pub /, ""); sub(/ .*/, ""); print m "." $0; tag = 0 }
                   /^#tag (raw\.)?supplied$/ { tag = 1 }' "$STD/../$f"
done | LC_ALL=C sort > "$TMP/std"
if ! cmp -s "$TMP/table" "$TMP/std"; then
    echo "FAIL: the #tag raw.supplied functions of std (>) differ from check.SUPPLIED (<):"
    diff "$TMP/table" "$TMP/std" || true
    exit 1
fi
echo "supplied: ok ($(wc -l < "$TMP/table") functions)"
