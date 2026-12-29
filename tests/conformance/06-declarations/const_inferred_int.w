// rules: decl.const.inferred expr.untyped.default
// kind: compile-error
// flags: --lib
X :: 5
f :: fn() -> u32 { return X }
