// rules: ffi.foreign.unsafe
// kind: compile-error
// flags: --lib
f :: #foreign "strlen" fn(s: rawptr) -> u64
