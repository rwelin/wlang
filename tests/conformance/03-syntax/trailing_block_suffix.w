// rules: syn.simple.shape
// kind: compile-error
// flags: --lib
// only an invocation without a suffix takes a trailing block
f :: fn() {
    @m()() { }
}
