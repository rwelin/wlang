// rules: lex.semi.position diag.loc.syntax
// kind: compile-error
// flags: --lib
// the automatic ";" after "1" is at the column after the literal; it is
// the unexpected token inside the parentheses
f :: fn() -> int {
    return (1
    )
}
