// rules: generic.def.pending stmt.switch.exhaustive
// kind: run
// A pending case value may be any member: the check reports no E0516
// (g(.b, ...) is exhaustive).
E :: enum { a; b }
g :: fn($w: E, x: E) -> int {
    switch x {
    case .a: return 1
    case w: return 2
    }
}
main :: fn(sys: *System) -> int { return g(.b, .a) - 1 }
