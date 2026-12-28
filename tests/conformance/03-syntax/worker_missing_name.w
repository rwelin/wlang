// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    parallel(p) worker(1, s) {}
}
