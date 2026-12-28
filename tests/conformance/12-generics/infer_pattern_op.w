// rules: generic.infer.pattern
// kind: compile-error
// flags: --lib
k :: fn(x: [$N + 1]int) -> int { return N }
