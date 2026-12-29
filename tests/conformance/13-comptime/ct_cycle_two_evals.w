// rules: ct.cycle ct.cycle.report
// kind: compile-error
// flags: --lib
// the cycle f -> g() -> g -> N -> f() -> f passes through two evaluations
// (f's array length and N's initialiser): E0907 at the first in source order
f :: fn() -> int {
    a : [g()]int
    return len(a)
}
g :: fn() -> int { return N }
N :: f()
