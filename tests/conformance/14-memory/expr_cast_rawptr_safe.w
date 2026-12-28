// rules: mem.unsafe.context
// kind: compile-error
// flags: --lib
f :: fn(p: rawptr) -> uint { return cast(uint, p) }
