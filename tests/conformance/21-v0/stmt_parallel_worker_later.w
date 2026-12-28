// rules: conf.impl.later v0.parse.full
// kind: compile-error
// flags: --lib
f :: fn() {
    parallel(p) for i in 0..3 worker(w, s) { }
}
