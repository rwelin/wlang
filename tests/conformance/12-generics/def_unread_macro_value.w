// rules: generic.def.pending stmt.error.unread_var
// kind: run
// The same, the invocation pending through a non-type argument.
m :: fn(n: int, c: code) -> code { return c }
g :: fn($T: type) -> int {
    e: Error
    if @m(size_of(T), e) != ok { return 1 }
    return 0
}
main :: fn(sys: *System) -> int { return g(int) }
