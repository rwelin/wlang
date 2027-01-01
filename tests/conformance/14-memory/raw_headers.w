// rules: mem.ref.addr mem.ref.hoff mem.ref.gen mem.header.gen mem.header.flags mem.header.size std.raw.api
// kind: run
fmt :: import "std/fmt"
mem :: import "std/mem"
raw :: import "std/raw"
main :: fn(sys: *System) -> int {
    xs: []i64
    xs, err := mem.make(sys.alloc, 4)
    if err != ok { return 1 }
    unsafe {
        b := raw.slice_block(xs)
        t := raw.slice_block(xs[2..])
        h := b.header
        _ = fmt.print(sys.stdout, "% % %\n", raw.diff(b.addr, h), raw.diff(t.addr, b.addr), t.header == h)
        g := raw.header_gen(h)
        _ = fmt.print(sys.stdout, "% % % %\n", g != 0, g != raw.GEN_RETIRED,
            raw.header_flags(h) & (raw.FLAG_STATIC | raw.FLAG_FRAME | raw.FLAG_POISON), raw.header_size(h) >= 32)
        // the element is at addr; header address = addr - hoff
        raw.store(t.addr, cast(i64, 77))
    }
    _ = fmt.print(sys.stdout, "%\n", xs[2])
    mem.free_slice(sys.alloc, xs)
    return 0
}
