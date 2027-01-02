// rules: generic.body.reach stmt.error.unread_var
// kind: run
// An Error variable read only by a macro argument in a branch that is
// statically unreachable for one instantiation: the skipped read counts,
// though the macro is never expanded there.
failed :: fn(x: code) -> code { return #quote($(x) != ok) }
g :: fn() -> (int, Error) { return 1, ok }
f :: fn(x: $T) -> int {
    n, e := g()
    if T == int {
        if @failed(e) { return 0 }
    }
    return n
}
main :: fn(sys: *System) -> int {
    return f(1) + f(2.0) - 2
}
