// rules: test.output.format trap.report.condition test.run.pass
// kind: test
mem :: import "std/mem"
io :: import "std/io"
fmt :: import "std/fmt"
mk :: fn(a: *Allocator) -> *int {
    p, e := mem.new(a, 5)
    _ = e
    return p
}
test "pass" { assert(1 == 1) }
test "trap\tx" (sys: *System) {
    _ = fmt.print(sys.stdout, "hello")
    x := 0
    assert(x ==
        1, "x=%", x)
}
test "leak" (sys: *System) {
    p := mk(sys.alloc)
    q: []int
    q, e := mem.make(sys.alloc, 4)
    _ = e
    _ = p
    _ = q
    _ = fmt.print(sys.stderr, "err\n")
}
test "leak1" (sys: *System) {
    q: []int
    q, e := mem.make(sys.alloc, 4)
    _ = e
    _ = q
}
test "req" {
    y := 0
    g(y)
}
g :: fn(x: int) requires x > 0 {}
