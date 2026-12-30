#!/bin/sh
# Prints the std modules that have test blocks, one per line, as paths
# relative to std/ (e.g. "list", "rt/flt"). The std tests of every
# implementation and target run exactly these, so a new module with tests
# is tested everywhere.
cd "$(dirname "$0")/../std" || exit 2
find . -name '*.w' -type f -exec grep -l '^test ' {} + | sed 's|^\./||; s|/[^/]*$||' | LC_ALL=C sort -u
