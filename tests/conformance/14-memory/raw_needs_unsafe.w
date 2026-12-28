// rules: std.raw.api mem.unsafe.context
// kind: compile-error
// flags: --lib
raw :: import "std/raw"
f :: fn(p: rawptr) -> u8 { return raw.load(u8, p) }
