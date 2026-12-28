// rules: ct.type_id
// kind: compile-error
// flags: --lib
id :: fn() -> u32 { return type_id(int) }
X :: id()
