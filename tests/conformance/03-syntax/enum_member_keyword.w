// rules: lex.ident.keyword syn.grammar.full
// kind: compile-error
// flags: --lib
// An enum member is an IDENT; a keyword is not one.
E :: enum { a; if; b }
