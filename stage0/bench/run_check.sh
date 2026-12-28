#!/bin/sh
# Lex+parse+check throughput benchmark: bench/run_check.sh <w-binary> [lines]
set -e
w=${1:-build/w}
lines=${2:-1000000}
dir=$(dirname "$w")
file="$dir/bench_check_$lines.w"
if [ ! -f "$file" ]; then
    sh "$(dirname "$0")/gen_check.sh" "$lines" > "$file"
fi
"$w" check --lib --stats "$file"
