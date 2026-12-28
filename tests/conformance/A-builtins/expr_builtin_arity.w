// rules: builtin.args.count
// kind: compile-error
// flags: --lib
f :: fn(x: []int) -> int { return len(x, x) }
