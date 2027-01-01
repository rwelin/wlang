// rules: conf.impl.later conf.parse.full
// kind: compile-error
// flags: --lib
f :: fn() {
    parallel(p) { g() }
}
g :: fn() {}
