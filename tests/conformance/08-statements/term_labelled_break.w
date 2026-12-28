// rules: stmt.term.def stmt.term.missing
// kind: compile-error
// flags: --lib
// the inner break targets the outer "while true", so the outer loop does
// not terminate
f :: fn() -> int {
    outer: while true {
        while true { break outer }
    }
}
