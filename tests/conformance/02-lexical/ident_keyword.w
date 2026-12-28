// rules: lex.ident.keyword lex.keyword.list
// kind: compile-error
// flags: --lib
// "worker" is a keyword (§2.5): it cannot be used as a name
f :: fn() {
    worker := 1
}
