// rules: core.alloc.resize core.cap.optional
// kind: run
// mem.grow resizes in place when the allocator can (the arena's last
// block), and copies when it cannot or has no resize member
fmt :: import "std/fmt"
mem :: import "std/mem"
raw :: import "std/raw"
Counts :: struct { parent: *Allocator; resizes: int; refused: int }
c_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    c := from_any(Counts, data)
    return c.parent.alloc(c.parent.data, size, align)
}
c_free :: unsafe fn(data: any, block: raw.Block) {
    c := from_any(Counts, data)
    c.parent.free(c.parent.data, block)
}
c_resize :: unsafe fn(data: any, block: raw.Block, new_size: int) -> bool {
    c := from_any(Counts, data)
    c.refused += 1
    return false
}
addr :: fn(a: []int) -> uint {
    unsafe { return cast(uint, raw.slice_block(a).addr) }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    // an allocator written before resize existed: the member is none
    c := Counts.{ parent = sys.alloc }
    plain := Allocator.{ data = to_any(&c), alloc = c_alloc, free = c_free }
    _ = fmt.print(w, "plain has resize: %\n", plain.resize != none)
    s: []int
    s, err := mem.make(&plain, 2)
    if err != ok { return 1 }
    s[1] = 5
    sa := addr(s)
    g, err2 := mem.grow(&plain, s, 3, 6)
    if err2 != ok { return 1 }
    _ = fmt.print(w, "plain: % % % moved %\n", len(g), g[1], g[2], sa != addr(g))
    // one that refuses
    refusing := Allocator.{ data = to_any(&c), alloc = c_alloc, free = c_free, resize = c_resize }
    h, err3 := mem.grow(&refusing, g, 4, 7)
    if err3 != ok { return 1 }
    _ = fmt.print(w, "refusing: % % % asked %\n", len(h), h[1], h[3], c.refused)
    mem.free_slice(&plain, h)
    // the arena grows its last block in place
    ar := mem.arena(sys.alloc, 1024)
    aa := mem.arena_allocator(&ar)
    x: []int
    x, err4 := mem.make(&aa, 2)
    if err4 != ok { return 1 }
    x[0] = 1
    xa := addr(x)
    y, err5 := mem.grow(&aa, x, 10, 2)
    if err5 != ok { return 1 }
    _ = fmt.print(w, "arena: % % % moved %\n", len(y), y[0], y[9], xa != addr(y))
    one: []u8
    one, err6 := mem.make(&aa, 1)
    if err6 != ok { return 1 }
    ya := addr(y)
    z, err7 := mem.grow(&aa, y, 11, 3)
    if err7 != ok { return 1 }
    _ = fmt.print(w, "arena, not last: % % moved %\n", z[9], z[10], ya != addr(z))
    mem.arena_release(&ar)
    return 0
}
