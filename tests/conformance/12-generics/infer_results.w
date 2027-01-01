// rules: generic.infer.expected_results generic.infer.expected stmt.define.reuse stmt.return.call_types stmt.else.error
// kind: run
// `$` variables in the results of a call with several results are bound
// from the expected type of each result's position: the places of an
// assignment, the existing variables of a define, the left side of an
// else clause, and the function's results for `return f()`.
fmt :: import "std/fmt"

Bad :: error "bad"

two :: fn(n: int) -> ($A, [2]$B) {
    a: A
    b: [2]B
    return a, b
}
make :: fn(n: int) -> ([]$T, Error) {
    if n < 0 { return _, Bad }
    xs: []T
    return xs, ok
}
pair :: fn(n: int) -> ($T, int) {
    x: T
    return x, n
}
forward :: fn(n: int) -> ([]u8, Error) { return make(n) }
forward2 :: fn() -> (string, [2]bool) { return two(1) }

main :: fn(sys: *System) -> int {
    s := "x"
    b: [2]bool
    s, b = two(0)                       // assignment to typed places
    f: f64
    f, n := pair(7)                     // an existing variable of a define
    xs: []int
    xs, err := make(3)
    if err != ok { return 1 }
    ys: []string
    ys = make(2) else { return 1 }      // the left side of an else clause
    zs, e2 := forward(1)
    if e2 != ok { return 1 }
    t, u := forward2()
    _ = fmt.print(sys.stdout, "[%] % % % % % % [%] %\n", s, b[1], f, n, len(xs), len(ys), len(zs), t, u[0])
    return 0
}
