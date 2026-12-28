// rules: lex.ident.blank
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int {
    return _ + x
}
