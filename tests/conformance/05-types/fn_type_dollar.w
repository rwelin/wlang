// rules: type.fn.no_dollar
// kind: compile-error
// flags: --lib
f :: fn(g: fn($T: type) -> int) {}
