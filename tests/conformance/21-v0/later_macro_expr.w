// rules: v0.later.report conf.impl.later lex.token.at
// kind: compile-error
// A macro invocation in expression position is E0001 at its '@', and
// nothing else is reported: not the missing main, not the undefined names.
f :: fn() -> int {
    x := undefined_before
    y := @m.expand(x + 1, "a", ..rest)
    return y + undefined_after
}
