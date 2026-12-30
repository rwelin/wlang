// rules: ct.build.option ct.build.target
// kind: run
// flags: --audit=off
// build_option is a comptime-known string: the audit and instrument
// settings, and the target (whose value depends on the backend)
fmt :: import "std/fmt"
T :: build_option("target")
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "audit %, instrument %\n", build_option("audit"), build_option("instrument"))
    known := T == "interp" || T == "c" || T == "linux-aarch64"
    _ = fmt.print(sys.stdout, "target known: %\n", known)
    N :: len(build_option("audit"))
    a: [N]u8
    _ = fmt.print(sys.stdout, "% %\n", len(a), build_option("target") == T)
    return 0
}
