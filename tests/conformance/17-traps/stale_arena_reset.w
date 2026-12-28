// rules: mem.alloc.arena mem.check.shared_gen trap.msg.table
// kind: trap
mem :: import "std/mem"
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
    ar := mem.arena(sys.alloc, 1024)
    defer mem.arena_release(&ar)
    al := mem.arena_allocator(&ar)
    p := new_int(&al, 7)
    assert(p.* == 7)
    mem.arena_reset(&ar)
    return p.*
}
