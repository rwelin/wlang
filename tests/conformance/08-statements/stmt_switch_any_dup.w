// rules: stmt.switch.any
// kind: compile-error
// flags: --lib
f :: fn(a: any) {
    switch a {
    case int:
    case i64:
    else:
    }
}
