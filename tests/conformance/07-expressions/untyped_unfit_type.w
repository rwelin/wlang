// rules: expr.untyped.default expr.untyped.int expr.untyped.float expr.op.mismatch expr.assignable
// kind: compile-error
// flags: --lib
// a literal that cannot take the expected type takes its default type
f :: fn(o: ?int) -> ?int { return o + 1 }
g :: fn() -> string { return 1 }
h :: fn(x: int) -> bool { return x < 2.5 }
k :: fn() {
    y : bool = 'a'
}
