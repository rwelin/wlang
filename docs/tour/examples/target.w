fmt :: import "std/fmt"
bits :: import "std/bits"
math :: import "std/math"

// build_option("target") is a compile-time string, and an `if` on it keeps
// only the selected branch (both are checked on every target).
where :: fn() -> string {
    if build_option("target") == "linux-aarch64" {
        return "native"
    } else if build_option("target") == "c" {
        return "C"
    }
    return "interpreted"
}

main :: fn(sys: *System) -> int {
    x : u32 = 0x00F0_0000
    _ = fmt.print(sys.stdout, "running %\n", where())
    _ = fmt.print(sys.stdout, "clz % ctz % popcount %\n", bits.clz(x), bits.ctz(x), bits.popcount(x))
    _ = fmt.print(sys.stdout, "sqrt(2) = %, round_even(2.5) = %\n", math.sqrt(2.0), math.round_even(2.5))
    return 0
}
