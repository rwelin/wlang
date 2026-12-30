// rules: syn.simple.shape
// kind: compile-error
// flags: --lib
// a trailing block follows only an expression statement
f :: fn() {
    x := @m() { }
}
