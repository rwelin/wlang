#!/bin/sh
# Informational (not part of `make test`): runs the out-of-scope tests that
# w1 could run, with W1_RUN_PAST_X=1 so that w1 runs a program whose only
# diagnostics are the temporary X0800/X0900.  Programs that call generics
# or need compile-time values then trap `unsupported` when they reach such
# code; the others exercise the interpreter beyond the in-scope suite
# (milestone 6c-1: 125 of 193 pass).
#
#   compiler/tests/past_x.sh <w1>
set -u
W1=$1
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
HERE=$(cd "$(dirname "$0")/.." && pwd)
tests=$(grep -v '^#' "$HERE/conformance-out-of-scope.txt" | grep -v "needs 'w1" | awk '{ print $1 }')
W1_RUN_PAST_X=1 XFAIL=/dev/null sh "$HERE/../tests/conformance/run.sh" "$W1" $tests
