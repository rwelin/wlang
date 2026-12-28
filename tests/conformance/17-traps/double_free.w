// rules: mem.free.checks trap.msg.impl_defined
// kind: trap
str :: import "std/str"
main :: fn(sys: *System) -> int {
    s, err := str.clone(sys.alloc, "twice")
    assert(err == ok)
    unsafe {
        raw_free(sys.alloc, s)
        raw_free(sys.alloc, s)
    }
    return 0
}
raw :: import "std/raw"
raw_free :: unsafe fn(a: *Allocator, s: string) { a.free(a.data, raw.string_block(s)) }
