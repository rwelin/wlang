// rules: macro.phase.cycle macro.phase.lookup
// kind: compile-error
// flags: --lib
// A misspelled field type of a struct that a module-scope derive reads:
// the lookup of Nope waits for the derive, which needs Q (E0907).
derive :: import "std/derive"
Q :: struct { o: Nope }
@derive.eq(Q, q_eq)
