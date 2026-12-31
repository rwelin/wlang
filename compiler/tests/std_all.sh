#!/bin/sh
# Writes DIR/all.w, a library that imports every std module (each directory
# of std with .w files, apart from std/rt and the examples), so that
# `w1 check --lib DIR` checks all of std (make check-self, self-native).
#
#   compiler/tests/std_all.sh <dir>
set -eu
mkdir -p "$1"; OUT=$(cd "$1" && pwd)/all.w
cd "$(dirname "$0")/../../std"
find . -name '*.w' ! -path './rt/*' ! -path '*/examples/*' |
    sed 's|^\./||; s|/[^/]*$||' | LC_ALL=C sort -u |
    awk 'BEGIN { print "// Imports every std module (written by compiler/tests/std_all.sh)." }
         { n = $0; gsub("/", "_", n); print n "_ :: import \"std/" $0 "\"" }' > "$OUT"
