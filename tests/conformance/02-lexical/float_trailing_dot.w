// rules: lex.float.dot expr.select.none
// kind: compile-error
// flags: --lib
// "1." is the INT 1 followed by "." (here: a selection of "e5" from an int)
x :: 1.e5
