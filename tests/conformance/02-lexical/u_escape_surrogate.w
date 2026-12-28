// rules: lex.escape.u
// kind: compile-error
// flags: --lib
x :: '\u{D800}'
