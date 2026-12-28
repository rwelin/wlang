// rules: expr.call.builtin_value
// kind: compile-error
// flags: --lib
f :: fn() {
    g := len
}
