// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
f :: fn() {
    X :: X + 1
}
