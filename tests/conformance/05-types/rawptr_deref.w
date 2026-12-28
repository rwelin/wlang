// rules: mem.unsafe.rawptr
// kind: compile-error
// flags: --lib
f :: fn(p: rawptr) -> u8 { return p.* }
