// rules: generic.decl.form
// kind: compile-error
// flags: --lib
id : fn(x: int) -> int : fn(x: $T) -> T { return x }
