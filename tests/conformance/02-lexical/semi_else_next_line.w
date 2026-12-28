// rules: lex.semi.only
// kind: compile-error
// flags: --lib
f :: fn(c: bool) -> int {
    if c {
        return 1
    }
    else {
        return 2
    }
}
