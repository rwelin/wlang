// rules: stmt.switch.any stmt.switch.dup type.alias.int
// kind: compile-error
// flags: --lib
f :: fn(a: any) -> int {
    switch a {
    case int: return 1
    case i64: return 2
    else: return 0
    }
}
