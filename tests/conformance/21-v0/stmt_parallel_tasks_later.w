// rules: conf.impl.later v0.parse.full
// kind: compile-error
// flags: --lib
f :: fn() {
    parallel(p) { g() }
}
g :: fn() {}
