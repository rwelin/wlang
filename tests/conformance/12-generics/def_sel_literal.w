// rules: generic.def.select generic.def.check
// kind: compile-error
// Under a pending selection, an error that no binding avoids (a literal
// out of range) is still reported.
E :: enum { a; b }
g :: fn($e: E) -> int {
    switch e {
    case .a: return 0
    case .b:
        x: u8 = 300
        return x
    }
}
main :: fn(sys: *System) -> int { return g(.a) }
