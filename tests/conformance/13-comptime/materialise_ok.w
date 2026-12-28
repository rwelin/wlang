// rules: ct.materialise.ok ct.where.any_fn ct.once
// kind: run
fmt :: import "std/fmt"
E :: enum { a; b }
U :: union { n: int; s: string }
P :: struct { e: E; u: U; o: ?f64; xs: [3]int; s: string; f: fn(x: int) -> int; err: Error }
Bad :: error "bad"
inc :: fn(x: int) -> int { return x + 1 }
build :: fn() -> P {
    xs : [3]int
    for i in 0..3 { xs[i] = i * i }
    return .{ e = .b, u = .s("text"), o = 2.5, xs = xs, s = "static", f = inc, err = Bad }
}
K :: build()
main :: fn(sys: *System) -> int {
    p := K
    q := #run build()
    _ = fmt.print(sys.stdout, "% % % % % % %\n", p.e == .b, unwrap(p.u.s), unwrap(p.o), p.xs[2], q.s, q.f(41), p.err)
    return 0
}
