// rules: type.union.inspect_bad
// kind: compile-error
// flags: --lib
U :: union { a: ?int; b }
f :: fn(x: U) -> bool { return x.a == none }
