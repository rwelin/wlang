// rules: generic.decl.form fn.literal.generic
// kind: compile-error
// flags: --lib
f :: fn() {
    g := fn(x: $T) -> T { return x }
}
