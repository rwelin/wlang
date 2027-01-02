// rules: generic.body.per_inst stmt.term.missing
// kind: compile-error
// A witness of the definition check of 13-comptime/reach_static_return.w (M2a):
// with K false, the ends of both bodies are reachable.
f :: fn($K: bool) -> int {
    if K { return 1 }
}
g :: fn($K: bool) -> int {
    if K { return 1 }
    x := 2
}
main :: fn(sys: *System) -> int { return f(false) + g(false) - 2 }
