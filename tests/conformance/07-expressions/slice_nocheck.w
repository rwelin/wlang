// rules: expr.slice.nocheck mem.check.derive
// kind: run
// slicing a stale slice does not access memory and does not trap; only an
// element access does
fmt :: import "std/fmt"
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    xs: []int
    xs, _ = mem.make(sys.alloc, 4)
    mem.free_slice(sys.alloc, xs)
    ys := xs[1..3]
    zs := ys[..1]
    _ = fmt.print(sys.stdout, "% %\n", len(ys), len(zs))
    return 0
}
