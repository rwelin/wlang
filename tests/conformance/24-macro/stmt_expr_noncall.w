// rules: macro.splice.category stmt.expr.call macro.loc.rule
// kind: compile-error
// An expression spliced in statement position must be a call (E0210 at
// its first token: the invocation for quoted code, the argument for a
// macro argument).
quoted :: fn() -> code { return #quote(1 + 2) }
same :: fn(e: code) -> code { return e }
f :: fn() {
    @quoted()
}
g :: fn() {
    @same(  3 + 4)
}
main :: fn(sys: *System) -> int { return 0 }
