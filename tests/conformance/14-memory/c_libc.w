// rules: ctarget.foreign ffi.foreign.decl ffi.foreign.abi ffi.ctype.def ffi.std_c ffi.memory.c
// kind: c-run
// #foreign calls of real C library functions on the c target: integer,
// double, rawptr and struct (div_t) parameters and results, memory obtained
// from C read with std/raw.
c :: import "std/c"
raw :: import "std/raw"
fmt :: import "std/fmt"
DivT :: struct { quot: c.int; rem: c.int }
c_strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> c.size_t
c_labs :: #foreign "labs" unsafe fn(x: c.long) -> c.long
c_sqrt :: #foreign "sqrt" unsafe fn(x: c.double) -> c.double
c_div :: #foreign "div" unsafe fn(n: c.int, d: c.int) -> DivT
c_toupper :: #foreign "libc:toupper" unsafe fn(ch: c.int) -> c.int
c_malloc :: #foreign "malloc" unsafe fn(n: c.size_t) -> rawptr
c_free :: #foreign "free" unsafe fn(p: rawptr)
c_memset :: #foreign "memset" unsafe fn(p: rawptr, v: c.int, n: c.size_t) -> rawptr
main :: fn(sys: *System) -> int {
    s, err := c.cstring(sys.alloc, "hello, C")
    if err != ok { return 1 }
    n : u64 = 0
    l : i64 = 0
    q : f64 = 0.0
    d := DivT.{}
    up : i32 = 0
    sum := 0
    unsafe {
        n = c_strlen(c.addr(s))
        l = c_labs(-9000000000)
        q = c_sqrt(2.25)
        d = c_div(-17, 5)
        up = c_toupper('q')
        p := c_malloc(16)
        _ = c_memset(p, 7, 16)
        for i in 0..16 { sum += cast(int, raw.load(u8, raw.offset(p, i))) }
        c_free(p)
        sys.alloc.free(sys.alloc.data, raw.slice_block(s))
    }
    _ = fmt.print(sys.stdout, "% % % % % % %\n", n, l, q, d.quot, d.rem, up, sum)
    return 0
}
