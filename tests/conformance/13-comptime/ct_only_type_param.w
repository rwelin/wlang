// rules: ct.only.fn ct.only.body generic.param.type_needs_dollar
// kind: run
// A non-$ type parameter makes the function compile-time-only (it is not
// generic); its calls are evaluated at compile time.
fmt :: import "std/fmt"
words :: fn(t: type) -> int { return (size_of(t) + 7) / 8 }
N :: words([20]u8)
main :: fn(sys: *System) -> int {
    a: [N]u64
    _ = fmt.print(sys.stdout, "% %\n", len(a), #run words(struct { a: int; b: bool }))
    return 0
}
