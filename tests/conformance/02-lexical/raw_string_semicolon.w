// rules: lex.semi.insert lex.semi.position lex.raw.verbatim
// kind: compile-error
// flags: --lib
// for a raw string spanning lines, the automatic semicolon is inserted at
// the end of the line holding the closing backtick
f :: fn() -> string {
    return (`a
b`
    )
}
