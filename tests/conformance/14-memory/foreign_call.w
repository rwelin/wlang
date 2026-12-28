// rules: ffi.foreign.decl ffi.foreign.abi ffi.foreign.name ffi.std_c
// kind: run
c :: import "std/c"
strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> c.size_t
puts :: #foreign "libc:puts" unsafe fn(s: rawptr) -> c.int
main :: fn(sys: *System) -> int {
    b, err := c.cstring(sys.alloc, "from C")
    assert(err == ok)
    n: u64 = 0
    unsafe {
        n = strlen(c.addr(b))
        _ = puts(c.addr(b))
        sys.alloc.free(sys.alloc.data, raw.slice_block(b))
    }
    return cast(int, n)
}
raw :: import "std/raw"
