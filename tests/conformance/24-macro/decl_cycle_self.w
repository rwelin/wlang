// rules: macro.phase.cycle macro.phase.lookup ct.cycle.report
// kind: compile-error
// flags: --lib
// The type argument needs N, which only this expansion declares.
gen :: fn($T: type, name: code) -> code { return #quote { $(name) :: 4 } }
@gen(P, N)
P :: struct { a: [N]int }
