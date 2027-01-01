fmt :: import "std/fmt"

// Known while compiling: "interp", "c" or "linux-aarch64".
TARGET :: build_option("target")

backend :: fn() -> string {
    if TARGET == "linux-aarch64" {
        return "native code"
    } else if TARGET == "c" {
        return "C, through a C compiler"
    }
    return "w1's interpreter"
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "running on %\n", backend())
    return 0
}
