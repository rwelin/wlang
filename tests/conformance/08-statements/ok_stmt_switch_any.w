// rules: stmt.switch.any conf.impl.accept
// kind: check
// flags: --lib
S :: struct { x: int }
f :: fn(a: any) -> int {
    switch a {
    case int(v): return v
    case S(s): return s.x
    case string, bool: return 1
    else: return 0
    }
}
