// rules: ct.registry.def
// kind: compile-error
// flags: --lib
// The registry and the key must be comptime-known (E0486), the key a
// string (E0450).
R :: struct {}
f :: fn(s: string) -> StaticId { return static_id(R, s) }
g :: fn() -> StaticId { return static_id(R, 1) }
h :: fn(t: type) -> StaticId { return static_id(t, "a") }
