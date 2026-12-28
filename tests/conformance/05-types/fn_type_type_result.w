// rules: type.fn.no_type_result
// kind: compile-error
// flags: --lib
f :: fn(g: fn() -> type) {}
