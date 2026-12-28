// rules: ffi.foreign.name
// kind: compile-error
// flags: --lib
c :: import "std/c"
f :: #foreign "" unsafe fn(x: c.int) -> c.int
