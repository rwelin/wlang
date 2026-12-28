// rules: ct.foreign
// kind: compile-error
// flags: --lib
strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> u64
N :: strlen(0)
