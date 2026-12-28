// rules: expr.call.unsafe mem.unsafe.context
// kind: compile-error
// flags: --lib
strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> u64
f :: fn(p: rawptr) -> u64 { return strlen(p) }
