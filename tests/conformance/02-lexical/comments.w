// rules: lex.comment.line lex.comment.lf lex.ws.separate lex.src.position
// kind: compile-error
// flags: --lib
// a comment line; "strings" and 'c' and `raw` inside comments are ignored
f :: fn() -> int {   // trailing comment
    x := 1 // the LF after this comment still ends the statement
    y := x
	+ 2		// so this line starts a new statement, with "+"
    return y
}
