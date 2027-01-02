// rules: stmt.reach.static stmt.if.static stmt.term.missing
// kind: run
// In an instantiation, a body whose end is statically unreachable needs no
// return after it.
f :: fn($K: bool) -> int {
    if K { return 1 }
}
g :: fn($K: bool) -> int {
    if K { return 1 }
    x := 2
}
main :: fn(sys: *System) -> int { return f(true) + g(true) - 2 }
