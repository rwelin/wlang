// rules: mem.check.order
// kind: run
// an empty stale slice is never dereferenced
fmt :: import "std/fmt"
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    xs: []int
    xs, _ = mem.make(sys.alloc, 2)
    mem.free_slice(sys.alloc, xs)
    n := 0
    for x in xs[1..1] { n += x }
    _ = fmt.print(sys.stdout, "% %\n", n, len(xs[..0]))
    return 0
}
