// rules: generic.body.reach stmt.reach.static
// kind: run
// A static condition over a compile-time parameter guards a fold that
// traps for the other instantiations.
first :: fn($t: type) -> int {
    if type_info(t).record != none { return field_info(t, 0).offset }
    return 0
}
P :: struct { a: int }
main :: fn(sys: *System) -> int { return first(int) + first(P) }
