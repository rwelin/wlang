// rules: diag.loc.syntax lex.semi.position
// kind: compile-error
// flags: --lib
x :: (1   // the automatic semicolon is just after the 1
y :: 2
