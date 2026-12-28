// rules: syn.parallel.label
// kind: compile-error
// flags: --lib
main :: fn() {
    l: parallel(p) worker(w, s) { f() }
}
