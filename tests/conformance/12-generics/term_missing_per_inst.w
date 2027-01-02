// rules: generic.body.per_inst stmt.term.missing
// kind: compile-error
// Termination is checked per instantiation: with K false, the ends of both
// bodies are reachable (with K true they are not, 13-comptime/
// reach_static_return.w; the definition check reports neither,
// generic.def.select).
f :: fn($K: bool) -> int {
    if K { return 1 }
}
g :: fn($K: bool) -> int {
    if K { return 1 }
    x := 2
}
main :: fn(sys: *System) -> int { return f(false) + g(false) - 2 }
