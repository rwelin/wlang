// rules: ct.trap.dep stmt.reach.static
// kind: run
// A static `if` whose condition traps for the instantiation is a trap
// statement: its branches are statically unreachable, so the negative
// length of the else branch is not checked.
f :: fn($N: int, deep: bool) -> int {
    if deep {
        if 10 / (N - 1) > 3 { return 1 } else { a: [N - 2]int; return len(a) }
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(1, len(sys.args) > 5) }
