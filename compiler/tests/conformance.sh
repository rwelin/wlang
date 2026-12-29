#!/bin/sh
# Runs the in-scope subset of the conformance suite with w1: the tests
# listed in compiler/conformance-scope.txt, with the known failures of
# compiler/conformance-known-failures.txt (none in milestone 6c-1).
#
#   compiler/tests/conformance.sh <w1> [extra run.sh filters...]
set -u
W1=$1; shift
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
tests=$(grep -v '^#' "$HERE/conformance-scope.txt" | awk 'NF { print $1 }')
XFAIL=$HERE/conformance-known-failures.txt sh "$HERE/../tests/conformance/run.sh" "$W1" $tests "$@"
