// rules: syn.simple.shape
// kind: compile-error
// flags: --lib
main :: fn() {
    a.b: for x in xs {}
}
