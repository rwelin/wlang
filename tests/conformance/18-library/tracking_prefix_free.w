// rules: mem.alloc.free_size std.core.api
// kind: run
// str.finish and list.take return a prefix of their block, so str.free and
// mem.free_slice pass free a shorter size than alloc returned; mem.tracking
// still counts every byte back (the regression of TD-S22).
fmt :: import "std/fmt"
mem :: import "std/mem"
str :: import "std/str"
list :: import "std/list"
raw :: import "std/raw"

main :: fn(sys: *System) -> int {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)

    b := str.builder(&a)
    _ = str.append(&b, "abc")
    s := str.finish(&b)
    _ = fmt.print(sys.stdout, "% live % %\n", s, mem.live_blocks(&tr), mem.live_bytes(&tr) >= 3)
    str.free(&a, s)
    _ = fmt.print(sys.stdout, "string freed: % %\n", mem.live_blocks(&tr), mem.live_bytes(&tr))

    l: list.List(int) = list.init(&a)
    _ = list.push(&l, 7)
    xs := list.take(&l)
    _ = fmt.print(sys.stdout, "% live %\n", len(xs), mem.live_blocks(&tr))
    mem.free_slice(&a, xs)
    _ = fmt.print(sys.stdout, "slice freed: % %\n", mem.live_blocks(&tr), mem.live_bytes(&tr))

    // An alignment above the 16-byte record keeps the address aligned.
    unsafe {
        blk, err := a.alloc(a.data, 5, 64)
        if err != ok { return 1 }
        _ = fmt.print(sys.stdout, "aligned % live % %\n", cast(uint, blk.addr) % 64 == 0,
                      mem.live_blocks(&tr), mem.live_bytes(&tr))
        a.free(a.data, blk)
    }
    _ = fmt.print(sys.stdout, "all freed: % %\n", mem.live_blocks(&tr), mem.live_bytes(&tr))
    return 0
}
