// rules: decl.shadow.local
// kind: compile-error
// flags: --lib
f :: fn(o: ?int) {
    v := 3
    if v := o { _ = v }
}
