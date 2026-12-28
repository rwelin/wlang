// rules: fn.decl.const fn.result.names stmt.define.multi stmt.assign.order stmt.return.count expr.call.results
// kind: run
fmt :: import "std/fmt"
divmod :: fn(a: int, b: int) -> (q: int, r: int) {
    return a / b, a % b
}
swap :: fn(a: string, b: string) -> (string, string) { return b, a }
twice :: fn(f: fn(x: int) -> int, x: int) -> int { return f(f(x)) }
inc :: fn(x: int) -> int { return x + 1 }
fact :: fn(n: int) -> int {
    if n <= 1 { return 1 }
    return n * fact(n - 1)
}
pass_through :: fn() -> (int, int) { return divmod(17, 5) }
main :: fn(sys: *System) -> int {
    w := sys.stdout
    q, r := divmod(17, 5)
    _ = fmt.print(w, "% %\n", q, r)
    a, b := swap("x", "y")
    _ = fmt.print(w, "% %\n", a, b)
    a, b = b, a
    _ = fmt.print(w, "% %\n", a, b)
    _ = fmt.print(w, "% %\n", twice(inc, 5), fact(20))
    sq := fn(x: int) -> int { return x * x }
    _ = fmt.print(w, "%\n", twice(sq, 3))
    c, d := pass_through()
    _ = fmt.print(w, "% %\n", c, d)
    _, e := divmod(9, 4)
    _ = fmt.print(w, "%\n", e)
    return 0
}
