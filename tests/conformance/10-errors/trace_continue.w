// rules: err.trace.handler err.trace.push
// kind: run
// a continue out of a handler in a loop with many live values (its
// release is a block of its own; tools/trace_gate.sh checks that the
// native register allocation is the same as with traces off)
A :: error "a"
g :: fn(i: int) -> (int, Error) {
    if i % 3 == 0 { return 0, A }
    return i * 7, ok
}
h :: fn(i: int) -> int { return i * 3 }
heavy :: fn(n: int) -> (int, Error) {
    a0 := n + 1; a1 := n + 2; a2 := n + 3; a3 := n + 4; a4 := n + 5; a5 := n + 6
    a6 := n + 7; a7 := n + 8; a8 := n + 9; a9 := n + 10; a10 := n + 11; a11 := n + 12
    a12 := n + 13; a13 := n + 14; a14 := n + 15; a15 := n + 16
    acc := 0
    for i in 0..n {
        v := g(i) else err {
            acc += h(i)
            if i > 20 { return acc, err }
            continue
        }
        acc += v + a0 * a15
    }
    return acc + a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + a8 + a9 + a10 + a11 + a12 + a13 + a14 + a15, ok
}
main :: fn(sys: *System) -> int {
    s := 0
    for n in 3..30 { r := heavy(n) else { continue }; s += r }
    return s % 100
}
