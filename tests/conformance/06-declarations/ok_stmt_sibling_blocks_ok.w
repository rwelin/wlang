// rules: decl.shadow.local conf.impl.accept
// kind: check
// flags: --lib
f :: fn() {
    if true { x := 1; _ = x }
    if true { x := 2; _ = x }
}
