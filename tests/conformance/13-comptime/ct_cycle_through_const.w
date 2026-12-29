// rules: ct.cycle ct.cycle.report
// kind: compile-error
// flags: --lib
// the declaration cycle A -> B -> f -> A passes through one evaluation,
// B's initialiser (A's is only folded): E0907 there, no E0309
A :: 1 + B
B :: 2 * f()
f :: fn() -> int { return A }
