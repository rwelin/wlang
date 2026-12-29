#!/bin/sh
# tools/cc_cached.sh CC ARGS...
#
# Runs the C compiler command `CC ARGS...` that builds one executable from
# one C file (ARGS hold `-o OUT` and exactly one argument ending in .c),
# through a cache: if the environment names a cache directory in W_CCACHE
# (and sha256sum or shasum exists), the executable is looked up there under
# a key made of the compiler's version, the command line without OUT, and
# the contents of the C file; on a hit it is copied to OUT and the compiler
# is not run.  A successful build is stored under its key; failures are
# never cached.  Any other command, or no cache, runs CC ARGS unchanged.
#
# The test scripts pass it as the C compiler for the C they generate
# (W_CC of tests/conformance/run.sh, the std and unit tests as C), so that
# an unchanged test program is not compiled again: for a deterministic C
# compiler the cached executable is the one the compilation would give.
# The key does not cover the system headers and libraries: after upgrading
# the C library without the compiler, empty the cache.  The Makefiles set
# W_CCACHE=build/cc-cache (top level); `make cc-cache-clean` empties it.
set -u
if [ $# -lt 1 ]; then
    echo "usage: $0 CC ARGS..." >&2
    exit 2
fi
DIR=${W_CCACHE:-}
SUM=
if [ -n "$DIR" ]; then
    if command -v sha256sum > /dev/null 2>&1; then SUM=sha256sum
    elif command -v shasum > /dev/null 2>&1; then SUM="shasum -a 256"
    fi
fi
[ -n "$SUM" ] || exec "$@"
# find OUT and the C file; the rest of the command line goes into the key
OUT=; SRC=; nsrc=0; key_args=; prev=
for a in "$@"; do
    if [ "$prev" = -o ]; then OUT=$a; prev=; key_args="$key_args -o OUT"; continue; fi
    case $a in
    -o) prev=-o; continue ;;
    -c|-E|-S|-M|-MM) exec "$@" ;;
    *.c) SRC=$a; nsrc=$((nsrc + 1)); key_args="$key_args SRC:$(basename "$a")"; continue ;;
    esac
    key_args="$key_args $a"
done
{ [ -n "$OUT" ] && [ "$nsrc" = 1 ] && [ -f "$SRC" ]; } || exec "$@"
KEY=$({ "$1" --version 2>/dev/null | head -1; echo "$key_args"; cat "$SRC"; } | $SUM | cut -c1-64)
[ ${#KEY} = 64 ] || exec "$@"
ENTRY=$DIR/$(echo "$KEY" | cut -c1-2)/$KEY
if [ -f "$ENTRY" ]; then
    # (touch: the entry was used; `make cc-cache-prune` removes unused ones)
    if cp "$ENTRY" "$OUT.tmp.$$" && mv -f "$OUT.tmp.$$" "$OUT"; then
        touch "$ENTRY"
        exit 0
    fi
    rm -f "$OUT.tmp.$$"
fi
"$@" || exit $?
mkdir -p "$(dirname "$ENTRY")" 2> /dev/null &&
    cp "$OUT" "$ENTRY.tmp.$$" 2> /dev/null && mv -f "$ENTRY.tmp.$$" "$ENTRY" 2> /dev/null ||
    rm -f "$ENTRY.tmp.$$"
exit 0
