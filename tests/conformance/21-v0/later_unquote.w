// rules: v0.later.report syn.name.unquote lex.token.unquote
// kind: compile-error
// flags: --lib
// Unquotes inside a quote, as operands and in name and string positions:
// E0001 is at the quote.
derive :: fn(name: string, t: type, cases: int) -> int {
    q := #quote {
        pub $(name) :: fn(v: $(t)) -> string {
            switch v { $(..cases) }
        }
        test $(name) { $(name)(.$(name)) }
    }
    return 0
}
