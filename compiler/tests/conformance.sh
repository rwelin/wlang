#!/bin/sh
# Runs the milestone-6a subset of the conformance suite with w1:
# the tests listed in compiler/conformance-scope.txt, strictly (no
# known-failure list).
#
#   compiler/tests/conformance.sh <w1> [extra run.sh filters...]
set -u
W1=$1; shift
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
tests=$(grep -v '^#' "$HERE/conformance-scope.txt" | awk 'NF { print $1 }')
XFAIL=/dev/null sh "$HERE/../tests/conformance/run.sh" "$W1" $tests "$@"
