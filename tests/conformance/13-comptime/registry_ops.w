// rules: ct.registry.opaque
// kind: compile-error
// flags: --lib
// A StaticId has no operations other than ==, != and static_key: no
// ordering, no arithmetic, no access to its representation.
R :: struct {}
f :: fn() -> bool { return static_id(R, "a") < static_id(R, "b") }
g :: fn() -> u32 { return static_id(R, "a").id }
