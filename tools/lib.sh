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
