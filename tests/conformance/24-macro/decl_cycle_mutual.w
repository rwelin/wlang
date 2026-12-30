// rules: macro.phase.cycle macro.phase.lookup ct.cycle.report
// kind: compile-error
// flags: --lib
// Each expansion's argument needs the name the other declares: E0907 at
// the first invocation of the cycle, nothing else.
gen :: fn(name: code, $v: int) -> code { return #quote { $(name) :: 1 } }
@gen(a, b)
@gen(b, a)
