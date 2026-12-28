// rules: type.any.repr type.zero.def decl.init.zeroable_var
// kind: compile-error
// flags: --lib
f :: fn() {
    a : any
}
