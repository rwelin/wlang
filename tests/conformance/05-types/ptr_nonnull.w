// rules: type.ptr.nonnull decl.init.zeroable_var type.zero.def
// kind: compile-error
// flags: --lib
f :: fn() {
    p : *int
}
