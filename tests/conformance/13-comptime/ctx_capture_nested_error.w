// rules: ct.trap.fail fn.requires.ct_params
// kind: compile-error
// cmd: run
// A clause's evaluation traps after an instantiation its own evaluation
// created was captured: the first clause's trap is kept, and the later
// clauses are not evaluated.
a :: fn($T: type) -> int {
    z := 0
    return 10 / z
}
id :: fn($T: type) -> int { return 3 }
b :: fn($T: type) -> int { return id(T) }
g :: fn($T: type) -> int
    requires a(T) > 0
    requires b(T) > 0
{
    return 1
}
main :: fn(sys: *System) -> int {
    return g(int)
}
