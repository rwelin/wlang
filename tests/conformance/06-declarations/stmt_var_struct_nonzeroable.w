// rules: decl.init.zeroable_var
// kind: compile-error
// flags: --lib
S :: struct { f: fn() }
f :: fn() {
    s : S
}
