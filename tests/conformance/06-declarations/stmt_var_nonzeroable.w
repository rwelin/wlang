// rules: decl.init.zeroable_var
// kind: compile-error
// flags: --lib
f :: fn() {
    p : *int
}
