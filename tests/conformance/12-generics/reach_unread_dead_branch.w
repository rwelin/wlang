// rules: generic.body.reach stmt.error.unread_var
// kind: run
// An Error variable read only in a branch that is statically unreachable
// for one instantiation: the skipped branch's read counts.
g :: fn() -> (int, Error) { return 1, ok }
f :: fn(x: $T) -> int {
    n, e := g()
    if T == int {
        if e != ok { return 0 }
    }
    return n
}
main :: fn(sys: *System) -> int {
    return f(1) + f(2.0) - 2
}
