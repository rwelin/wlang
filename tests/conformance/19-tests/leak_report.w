// rules: test.run.pass test.system test.output.format
// kind: test
// w test fails a test that leaks through sys.alloc and lists the blocks
// (spec 19); mem.tracking counts them for programs (spec 18.4).
mem :: import "std/mem"
list :: import "std/list"

test "no leak" (sys: *System) {
    l: list.List(int) = list.init(sys.alloc)
    _ = list.push(&l, 1)
    list.release(&l)
}

test "leaks a list" (sys: *System) {
    l: list.List(int) = list.init(sys.alloc)
    _ = list.push(&l, 1)
    p, err := mem.new(sys.alloc, 3.5)
    assert(err == ok && p.* == 3.5)
}

test "tracking counts" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    xs: []u8
    xs, err := mem.make(&a, 100)
    assert(err == ok && mem.live_blocks(&tr) == 1 && mem.live_bytes(&tr) == 100)
    mem.free_slice(&a, xs)
    assert(mem.live_blocks(&tr) == 0)
}
