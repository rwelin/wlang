// rules: stmt.switch.any
// kind: compile-error
// flags: --lib
f :: fn(a: any) -> int {
    switch a {
    case int(x), string: return 1
    else: return 0
    }
}
