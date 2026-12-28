// rules: ffi.foreign.ctypes
// kind: compile-error
// flags: --lib
f :: #foreign "g" unsafe fn(s: string) -> u64
