// rules: stmt.switch.any conf.impl.accept
// kind: check
// flags: --lib
f :: fn(a: any) -> int {
    switch a {
    case ([]u8)(b): return len(b)
    case (*int)(p): return p.*
    case int(_): return 1
    else: return 0
    }
}
