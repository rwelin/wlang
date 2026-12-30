// rules: lex.token.at
// kind: compile-error
// flags: --lib
// a keyword is not a macro name
f :: fn() {
    @if(true)
}
