// rules: conf.impl.accept
// kind: run
// example: 22_10.w
// spec 22.10 Calling C, with a main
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

fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    n, err := c_length(sys.alloc, "héllo")
    if err != ok { return 1 }
    _ = fmt.print(sys.stdout, "%\n", n)
    return 0
}
