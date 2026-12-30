// rules: ct.only.fn ct.only.body
// kind: run
// A function with a non-$ parameter and a `type` result is not a type
// function but a compile-time-only function; so is one taking a function
// with a `type` result.
fmt :: import "std/fmt"
pick :: fn(wide: bool) -> type {
    if wide { return i64 }
    return i8
}
apply :: fn(f: fn(wide: bool) -> type, wide: bool) -> type { return f(wide) }
A :: pick(true)
B :: apply(pick, false)
main :: fn(sys: *System) -> int {
    a: A = 1
    b: B = 2
    _ = fmt.print(sys.stdout, "% % % %\n", type_name(A), type_name(B), a, b)
    return 0
}
