#!/bin/sh
# tools/cc_cache_prune.sh DIR DAYS MB
#
# Prunes the C build cache of tools/cc_cached.sh in DIR: removes the entries
# not used for DAYS days, then, newest first (cc_cached.sh touches an entry
# when it is used), every entry beyond the first MB megabytes.  Run by
# `make cc-cache-prune`, which check and check-all run first.
set -u
if [ $# -ne 3 ]; then
    echo "usage: $0 DIR DAYS MB" >&2
    exit 2
fi
DIR=$1 DAYS=$2 MB=$3
{ [ -n "$DIR" ] && [ -d "$DIR" ]; } || exit 0
find "$DIR" -type f -mtime +"$DAYS" -exec rm -f {} +
find "$DIR" -type f -printf '%T@ %k %p\n' | sort -rn |
    awk -v max=$((MB * 1024)) '{ t += $2; if (t > max) { sub(/^[^ ]+ [^ ]+ /, ""); print } }' |
    while IFS= read -r f; do rm -f "$f"; done
exit 0
