#!/bin/sh
# Lex+parse throughput benchmark: bench/run.sh <w-binary> [lines]
set -e
w=${1:-build/w}
lines=${2:-1000000}
dir=$(dirname "$w")
file="$dir/bench_$lines.w"
if [ ! -f "$file" ]; then
    sh "$(dirname "$0")/gen.sh" "$lines" > "$file"
fi
"$w" parse --stats "$file"
