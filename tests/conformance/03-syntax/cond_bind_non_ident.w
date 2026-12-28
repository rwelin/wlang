// rules: syn.cond.ident
// kind: compile-error
// flags: --lib
main :: fn() {
    if a.b := f() {}
}
