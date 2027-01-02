// rules: generic.def.pending stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
// A pending case value is one member: a switch on an enum of three with
// one other case misses one for every binding, and an int switch is
// never exhaustive (E0516).
E :: enum { a; b; c }
g :: fn($w: E, x: E) -> int {
    switch x {
    case .a: return 1
    case w: return 2
    }
}
h :: fn($n: int, x: int) -> int {
    switch x {
    case 1: return 1
    case n: return 2
    }
}
