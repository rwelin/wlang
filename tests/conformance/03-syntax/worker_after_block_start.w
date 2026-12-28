// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    parallel(p) for i in 0..n worker(w, s) reduce(+) t {}
}
