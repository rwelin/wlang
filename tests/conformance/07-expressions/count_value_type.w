// rules: expr.assignable instr.prof.count
// kind: compile-error
// flags: --lib
prof :: import "std/prof"
f :: fn() {
    @prof.count("c", "x")
}
