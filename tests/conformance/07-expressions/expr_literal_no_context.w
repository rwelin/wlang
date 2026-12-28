// rules: expr.lit.untyped
// kind: compile-error
// flags: --lib
f :: fn() {
    x := .{ a = 1 }
}
