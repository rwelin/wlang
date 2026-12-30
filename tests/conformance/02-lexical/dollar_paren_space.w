// rules: lex.token.dollar lex.token.unquote
// kind: compile-error
// flags: --lib
// `$(` is one token only without a space: `$ (` is a '$' not followed by
// an identifier
f :: fn() -> int { return $ (1) }
