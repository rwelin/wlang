// rules: ct.foreign expr.call.order
// kind: compile-error
// flags: --lib
strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> u64
N :: strlen(0)
