// rules: type.rawptr.ops mem.unsafe.rawptr
// kind: compile-error
// flags: --lib
f :: fn(p: rawptr) -> rawptr { return p + 8 }
