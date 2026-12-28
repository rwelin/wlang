// rules: stmt.term.missing
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    while true { break }
}
