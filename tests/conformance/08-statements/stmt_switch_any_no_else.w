// rules: stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
f :: fn(a: any) -> int {
    switch a {
    case int(v): return v
    }
    return 0
}
