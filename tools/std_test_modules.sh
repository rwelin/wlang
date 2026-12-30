#!/bin/sh
# Prints the std modules that have test blocks, one per line, as paths
# relative to std/ (e.g. "list", "rt/flt"). The std tests of every
# implementation and target run exactly these, so a new module with tests
# is tested everywhere.
#
#   tools/std_test_modules.sh            every such module
#   tools/std_test_modules.sh --stage0   without the w1-only modules of
#                                        tools/std_w1_only.txt (and their
#                                        submodules), for frozen stage0
tools=$(cd "$(dirname "$0")" && pwd)
cd "$tools/../std" || exit 2
mods=$(find . -name '*.w' -type f -exec grep -l '^test ' {} + | sed 's|^\./||; s|/[^/]*$||' | LC_ALL=C sort -u)
if [ "${1:-}" = --stage0 ]; then
    skip=$(grep -v '^#' "$tools/std_w1_only.txt" | grep .)
    for m in $mods; do
        keep=1
        for s in $skip; do
            case $m in "$s"|"$s"/*) keep=0 ;; esac
        done
        [ $keep = 1 ] && echo "$m"
    done
else
    echo "$mods"
fi
