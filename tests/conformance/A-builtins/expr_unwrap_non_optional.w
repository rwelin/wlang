// rules: builtin.args.kind
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int { return unwrap(x) }
