// rules: type.fn.value type.zero.def decl.init.zeroable_var
// kind: compile-error
// flags: --lib
f :: fn() {
    g : fn(x: int) -> int
}
