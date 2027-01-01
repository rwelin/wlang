// rules: decl.init.alloc decl.init.guarantee std.core.api
// kind: run
fmt :: import "std/fmt"
mem :: import "std/mem"
P :: struct { p: *int }
main :: fn(sys: *System) -> int {
    n := 7
    xs: []int
    xs, e1 := mem.make(sys.alloc, 3)          // zeroable: zero-filled
    p, e2 := mem.new(sys.alloc, P.{ p = &n })        // non-zeroable: needs a value
    ys, e3 := mem.make_fill(sys.alloc, 2, P.{ p = &n })
    _ = fmt.print(sys.stdout, "% % % % % %\n", xs[0] + xs[1] + xs[2], p.p.*, ys[1].p.*, e1, e2, e3)
    mem.free_slice(sys.alloc, xs)
    mem.free(sys.alloc, p)
    mem.free_slice(sys.alloc, ys)
    return 0
}
