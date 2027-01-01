// rules: ct.trap.stmt stmt.error.unread_var stmt.reach.static
// kind: run
// The statements after a trap statement are statically unreachable; their
// reads of an Error variable count.
g :: fn() -> (int, Error) { return 1, ok }
f :: fn($t: type, deep: bool) -> int {
    n, e := g()
    if deep {
        _ = field_info(t, 0).offset
        if e != ok { return 0 }
    }
    return n
}
main :: fn(sys: *System) -> int { return f(int, len(sys.args) > 5) - 1 }
