#!/bin/sh
# Heavy-generic checker benchmark: bench/run_generic.sh <w-binary> [types]
set -e
w=${1:-build/w}
types=${2:-2000}
dir=$(dirname "$w")
file="$dir/bench_generic_$types.w"
if [ ! -f "$file" ]; then
    sh "$(dirname "$0")/gen_generic.sh" "$types" > "$file"
fi
"$w" check --stats "$file"
