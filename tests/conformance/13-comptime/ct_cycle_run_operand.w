// rules: ct.cycle ct.cycle.report
// kind: compile-error
// flags: --lib
// E0907 is located like E0901: for #run, at its operand
N :: #run f()
f :: fn() -> int {
    a : [N]int
    return len(a)
}
