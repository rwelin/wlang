// rules: lex.src.position diag.loc.primary
// kind: compile-error
// flags: --lib
// columns count bytes; a tab counts as one byte
f :: fn() -> int {
	s := "é€"; return s
}
