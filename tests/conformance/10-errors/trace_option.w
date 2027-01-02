// rules: ct.build.option err.trace.off
// kind: run
// build_option("error_trace") is "on" by default
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", build_option("error_trace"))
    return 0
}
