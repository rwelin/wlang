// rules: mem.box.def mem.box.frame decl.order.module
// kind: run
fmt :: import "std/fmt"
Acc :: struct { sum: int; depth: int }
walk :: fn(acc: *Acc, n: int) {
    local := n * 2
    p := &local
    acc.depth += 1
    if n > 0 { walk(acc, n - 1) }
    acc.sum += p.*          // still valid: this frame is alive
}
ackermann :: fn(m: int, n: int) -> int {
    if m == 0 { return n + 1 }
    if n == 0 { return ackermann(m - 1, 1) }
    return ackermann(m - 1, ackermann(m, n - 1))
}
is_even :: fn(n: int) -> bool {
    if n == 0 { return true }
    return is_odd(n - 1)
}
is_odd :: fn(n: int) -> bool {
    if n == 0 { return false }
    return is_even(n - 1)
}
main :: fn(sys: *System) -> int {
    acc := Acc.{}
    walk(&acc, 100)
    _ = fmt.print(sys.stdout, "% %\n", acc.sum, acc.depth)
    _ = fmt.print(sys.stdout, "% % %\n", ackermann(2, 3), is_even(1000), is_odd(7))
    return 0
}
