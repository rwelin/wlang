// rules: type.union.construct
// kind: compile-error
// flags: --lib
U :: union { n: int; e }
f :: fn() -> U { return .e(1) }
