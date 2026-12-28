// rules: mem.check.deref trap.msg.table
// kind: trap
raw :: import "std/raw"
new_int :: fn(a: *Allocator, v: int) -> *int {
    unsafe {
        b, err := a.alloc(a.data, 8, 8)
        assert(err == ok)
        raw.store(b.addr, v)
        return raw.make_ptr(int, b)
    }
}
main :: fn(sys: *System) -> int {
    a := sys.alloc
    p := new_int(a, 41)
    p.* += 1
    unsafe { a.free(a.data, raw.block_of(p)) }
    return p.*
}
