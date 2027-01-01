// rules: stmt.reach.static ct.known.fold
// kind: run
// A trapping fold in statically unreachable code of a non-generic
// function is not an error.
f :: fn() -> int {
    if false { return field_info(int, 0).offset }
    return 0
}
main :: fn(sys: *System) -> int { return f() }
