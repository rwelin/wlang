// --trace-ct: one line per run of a compile-time evaluation.
twice :: fn(v: code) -> code { return #quote($(v) + $(v)) }
square :: fn(x: int) -> int { return x * x }
N :: #run square(4)

main :: fn(sys: *System) -> int {
    a: [N]int
    return @twice(len(a)) - 32
}
