// rules: ct.trap.fail stmt.reach.static
// kind: run
// A call in statically unreachable code of an instantiation whose clause
// calls an invalid instantiation reports nothing, like a direct one.
g :: fn($T: type) -> bool requires size_of(T) == 4 { return true }
h :: fn($T: type) -> bool requires g(T) { return true }
main :: fn(sys: *System) -> int {
    if false { _ = h(int) }
    return 0
}
