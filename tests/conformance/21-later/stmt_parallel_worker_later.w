// rules: conf.impl.later conf.parse.full
// kind: compile-error
// flags: --lib
f :: fn() {
    parallel(p) for i in 0..3 worker(w, s) { }
}
