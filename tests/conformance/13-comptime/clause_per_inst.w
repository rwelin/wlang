// rules: fn.requires.ct_params generic.req.inst ct.trap.dep
// kind: run
// A compile-time requires clause is evaluated for each instantiation: a
// failing one under a run-time condition does not make a later valid
// one fail (exit 2).
one :: fn($T: type) -> int requires type_info(T).record != none { return 1 }
f :: fn($T: type, deep: bool) -> int {
    if deep { return one(T) }
    return 0
}
g :: fn($T: type) -> int { return one(T) + 1 }
P :: struct { a: int }
main :: fn(sys: *System) -> int { return f(int, false) + g(P) }
