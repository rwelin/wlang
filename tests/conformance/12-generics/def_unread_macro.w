// rules: generic.def.pending stmt.error.unread_var
// kind: run
// An Error variable read only in a pending (unexpanded) invocation is
// read: no E0502.
m :: fn($T: type, c: code) -> code { return c }
g :: fn($T: type) -> int {
    e: Error
    if @m(T, e) != ok { return 1 }
    return 0
}
main :: fn(sys: *System) -> int { return g(int) }
