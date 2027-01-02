// rules: generic.def.pending stmt.error.unread_var
// kind: run
// The same for an Error call result.
m :: fn($T: type, c: code) -> code { return c }
E1 :: error "x"
f :: fn() -> Error { return E1 }
g :: fn($T: type) -> int {
    e := f()
    _ = @m(T, e)
    return 0
}
main :: fn(sys: *System) -> int { return g(int) }
