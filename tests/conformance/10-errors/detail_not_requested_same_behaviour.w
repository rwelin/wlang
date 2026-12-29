// rules: err.detail.unobservable err.detail.bind
// kind: run
// the callee behaves the same whether or not its caller receives the detail
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub calls: int }
Counter :: struct { n: int }
step :: fn(c: *Counter) -> (int, Error(D)) {
    c.n += 1
    return c.n, Bad, D.{ calls = c.n * 10 }
}
main :: fn(sys: *System) -> int {
    c := Counter.{}
    a, e1 := step(&c)
    b, e2, d := step(&c)
    _, e3 := step(&c)
    _ = fmt.print(sys.stdout, "% % % % % % %\n", a, e1, b, e2, d.calls, e3, c.n)
    return 0
}
