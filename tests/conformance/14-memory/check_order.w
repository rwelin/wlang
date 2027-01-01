// rules: mem.check.order
// kind: trap
// on a stale reference the bounds check comes first
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    xs: []int
    xs, _ = mem.make(sys.alloc, 2)
    mem.free_slice(sys.alloc, xs)
    return xs[5]
}
