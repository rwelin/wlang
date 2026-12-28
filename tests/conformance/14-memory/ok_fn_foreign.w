// rules: ffi.foreign.decl ffi.ctype.def conf.impl.accept
// kind: check
// flags: --lib
c :: import "std/c"
strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> c.size_t
puts :: #foreign "libc:puts" unsafe fn(s: rawptr) -> c.int
cb :: #foreign "atexit" unsafe fn(f: unsafe fn()) -> c.int
f :: fn(p: rawptr) -> u64 {
    unsafe {
        return strlen(p)
    }
}
