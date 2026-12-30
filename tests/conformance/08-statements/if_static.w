// rules: stmt.if.static std.raw.syscall
// kind: run
// only the branch a comptime-known condition selects is part of the
// program: a #foreign call or raw.syscall in the other branch is checked
// but never reached, so every target builds and runs it
fmt :: import "std/fmt"
c :: import "std/c"
raw :: import "std/raw"
c_abs :: #foreign "abs" unsafe fn(x: c.int) -> c.int
LINUX :: build_option("target") == "linux-aarch64"
say :: fn(sys: *System, s: string) {
    if LINUX {
        // write(1, s, len(s)) by a system call (64 on aarch64 Linux)
        unsafe { _ = raw.syscall(64, 1, cast(int, cast(uint, raw.string_block(s).addr)), len(s), 0, 0, 0) }
    } else {
        _ = fmt.print(sys.stdout, "%", s)
    }
}
main :: fn(sys: *System) -> int {
    if false {
        unsafe { _ = c_abs(-3) }
    } else if LINUX && false {
        unsafe { _ = c_abs(-4) }
    }
    say(sys, "hello\n")
    return 0
}
