// rules: syn.cond.ident
// kind: compile-error
// flags: --lib
main :: fn() {
    while f() := g() {}
}
