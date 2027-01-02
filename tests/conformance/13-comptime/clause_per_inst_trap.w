// rules: fn.requires.ct_params ct.trap.dep trap.report.clause
// kind: trap
// A valid instantiation first, then a failing one reached at run time: it
// traps.
one :: fn($T: type) -> int requires type_info(T).record != none { return 1 }
f :: fn($T: type, deep: bool) -> int {
    if deep { return one(T) }
    return 0
}
g :: fn($T: type) -> int { return one(T) + 1 }
P :: struct { a: int }
Q :: struct { a: int }
main :: fn(sys: *System) -> int { return g(Q) + f(int, len(sys.args) > 0) }
