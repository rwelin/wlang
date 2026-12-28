// rules: syn.simple.shape
// kind: compile-error
// flags: --lib
main :: fn() {
    x, f() := 1, 2
}
