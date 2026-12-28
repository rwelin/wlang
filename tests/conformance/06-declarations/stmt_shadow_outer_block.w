// rules: decl.shadow.local
// kind: compile-error
// flags: --lib
f :: fn() {
    x := 1
    if true {
        x := 2
    }
}
