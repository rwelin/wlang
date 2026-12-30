// rules: std.meta.api ct.trap.error
// kind: compile-error
// flags: --lib
// offset_of requires a field of that name: violated at compile time, E0901.
meta :: import "std/meta"
S :: struct { a: u8 }
A :: meta.offset_of(S, "a")
B :: meta.offset_of(S, "z")
