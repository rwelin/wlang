// rules: stmt.term.missing stmt.term.def
// kind: compile-error
// flags: --lib
// a "while true" loop with a break that targets it does not terminate
f :: fn(x: int) -> int {
    while true {
        if x > 0 { break }
    }
}
