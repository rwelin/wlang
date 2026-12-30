// rules: syn.simple.shape
// kind: compile-error
// flags: --lib
// only a macro invocation takes a trailing block
f :: fn() {
    g() { }
}
g :: fn() {}
