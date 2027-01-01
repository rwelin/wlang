// rules: mem.alloc.nozero decl.init.alloc std.core.api
// kind: run
// an allocator that hands out dirty memory: the safe mem functions still
// initialise what they return
fmt :: import "std/fmt"
mem :: import "std/mem"
raw :: import "std/raw"
Dirty :: struct { parent: *Allocator }
d_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    d := from_any(Dirty, data)
    b, err := d.parent.alloc(d.parent.data, size, align)
    if err == ok { raw.fill(b.addr, 0xAB, size) }
    return b, err
}
d_free :: unsafe fn(data: any, b: raw.Block) {
    d := from_any(Dirty, data)
    d.parent.free(d.parent.data, b)
}
main :: fn(sys: *System) -> int {
    d := Dirty.{ parent = sys.alloc }
    a := Allocator.{ data = to_any(&d), alloc = d_alloc, free = d_free }
    xs: []int
    xs, e1 := mem.make(&a, 4)
    p, e2 := mem.new(&a, 5)
    ys, e3 := mem.make_fill(&a, 2, 7)
    _ = fmt.print(sys.stdout, "% % % % % % %\n", xs[0], xs[3], p.*, ys[0], ys[1], e1, e2 == e3)
    mem.free_slice(&a, xs)
    mem.free(&a, p)
    mem.free_slice(&a, ys)
    return 0
}
