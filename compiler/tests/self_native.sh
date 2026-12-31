#!/bin/sh
# The self-build on the native target (docs/native-aarch64.md): build/w1
# builds w1 natively (DIR/w1n); w1n builds itself again (the executable
# must be identical), writes the same C file as build/w1 for the compiler
# sources, and passes the conformance suite (its interpreter).
#
#   compiler/tests/self_native.sh <w1> <dir>
set -u
W1=$1; DIR=$2
case $W1 in /*) ;; *) W1=$(pwd)/$W1 ;; esac
mkdir -p "$DIR"; DIR=$(cd "$DIR" && pwd)
HERE=$(cd "$(dirname "$0")/.." && pwd)
if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != aarch64 ]; then
    echo "self-native: skipped (not an aarch64 Linux host)"
    exit 0
fi
W_STD=$HERE/../std; export W_STD
set -e
cd "$HERE"
"$W1" build --target=linux-aarch64 -o "$DIR/w1n" src
"$DIR/w1n" build --target=linux-aarch64 -o "$DIR/w1n2" src
cmp "$DIR/w1n" "$DIR/w1n2"
"$W1" build --target=c -o "$DIR/w1n_ref.c" src
"$DIR/w1n" build --target=c -o "$DIR/w1n_out.c" src
cmp "$DIR/w1n_ref.c" "$DIR/w1n_out.c"
"$DIR/w1n" check src
sh tests/std_all.sh "$DIR/std_all"
"$DIR/w1n" check --lib "$DIR/std_all"
XFAIL=$HERE/known-failures.txt sh ../tests/conformance/run.sh "$DIR/w1n"
echo "self-native: w1n builds itself (identical), its C output equals build/w1's, conformance suite passes"
