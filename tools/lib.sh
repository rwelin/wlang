# Shell functions of the test and benchmark scripts of tools/ and
# compiler/tests (sourced).

# The C compiler of the generated C: $CC, default cc (as make's CC); the
# Makefiles pass theirs.
CC=${CC:-cc}

# cc89 ARGS...: compile generated C as the C target requires (spec
# ctarget): $CC -std=c89 -pedantic-errors ARGS...
cc89() { $CC -std=c89 -pedantic-errors "$@"; }

# native_host WHAT: true on an aarch64 Linux host, the native target's;
# elsewhere prints "WHAT: skipped (not an aarch64 Linux host)" and fails.
native_host() {
    [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = aarch64 ] && return 0
    echo "$1: skipped (not an aarch64 Linux host)"
    return 1
}

# best CMD ARGS...: the best wall time in ms of 3 runs of CMD (output
# discarded), for the benchmarks
best() {
    b=
    for i in 1 2 3; do
        s=$(date +%s%N); "$@" > /dev/null 2>&1; e=$(date +%s%N)
        t=$(( (e - s) / 1000000 ))
        if [ -z "$b" ] || [ "$t" -lt "$b" ]; then b=$t; fi
    done
    echo "$b"
}
