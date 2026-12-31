// rules: generic.infer.expected expr.expected.positions generic.typefn.created
// kind: run
// `$` variables of a result type are bound from the expected type: a
// declared variable, a struct field, an assignment, a return, an argument
// and an array element; a type function's value parameter ($ops) too.
fmt :: import "std/fmt"
map :: import "std/map"

new_map :: fn(a: *Allocator) -> map.Map($K, $V, $ops) {
    return map.init(K, V, ops, a)
}
zero :: fn() -> $T {
    x: T
    return x
}
sized :: fn(x: $A) -> [2]$B {
    r: [2]B
    return r
}
Counts :: map.Map(string, int, map.STRING)
Pt :: struct { x: f64; s: string }

counts :: fn(a: *Allocator) -> Counts { return new_map(a) }
twice :: fn(n: int) -> int { return 2 * n }

main :: fn(sys: *System) -> int {
    m: Counts = new_map(sys.alloc)
    defer map.release(&m)
    _ = map.put(&m, "a", 1)
    c := counts(sys.alloc)
    defer map.release(&c)
    p := Pt.{ x = zero(), s = zero() }
    n := 5
    n = zero()
    b: [2]bool = sized("x")
    xs := [2]int.{ zero(), twice(zero()) }
    _ = fmt.print(sys.stdout, "% % % [%] % % % %\n", map.count(&m), map.count(&c), p.x, p.s, n, b[1], xs[0], xs[1])
    return 0
}
