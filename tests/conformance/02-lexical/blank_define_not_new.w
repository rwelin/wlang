// rules: lex.ident.blank stmt.define.new
// kind: compile-error
// flags: --lib
f :: fn() {
    _ := 5
}
