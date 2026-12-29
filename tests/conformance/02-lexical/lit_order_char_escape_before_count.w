// rules: lex.literal.order lex.escape.unknown diag.report.lex_token
// kind: compile-error
// flags: --lib
x :: 'a\q'
