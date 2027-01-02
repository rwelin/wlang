// rules: ct.trap.dep fn.requires.ct_params trap.report.clause
// kind: trap
// The same for a dependent call under a run-time condition: it traps with
// the first clause's compile-time trap.
a :: fn($T: type) -> int {
    z := 0
    return 10 / z
}
b :: fn($T: type) -> int { return 3 }
g :: fn($T: type) -> int
    requires a(T) > 0
    requires b(T) > 0
{
    return 7
}
f :: fn($T: type, d: bool) -> int {
    if d { return g(T) }
    return 0
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 0) }
