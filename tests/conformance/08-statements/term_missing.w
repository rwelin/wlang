// rules: stmt.term.missing stmt.term.def
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int {
    if x > 0 {
        return 1
    }
}
