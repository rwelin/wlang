// spec 22.10 Calling C [v0] (extracted verbatim)
c   :: import "std/c"
mem :: import "std/mem"

c_strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> c.size_t

pub c_length :: fn(a: *Allocator, s: string) -> (int, Error) {
    buf, err := c.cstring(a, s)            // NUL-terminated copy
    if err != ok { return _, err }
    defer mem.free_slice(a, buf)
    n : u64 = 0
    unsafe {
        n = c_strlen(c.addr(buf))
    }
    return cast(int, n), ok
}
