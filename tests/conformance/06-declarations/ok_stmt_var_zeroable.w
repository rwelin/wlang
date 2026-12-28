// rules: decl.init.zeroable_var conf.impl.accept
// kind: check
// flags: --lib
S :: struct { p: ?*int; n: int }
f :: fn() {
    s : S
    o : ?*int
    a : [0]*int
    _ = s; _ = o; _ = a
}
