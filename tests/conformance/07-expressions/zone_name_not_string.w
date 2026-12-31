// rules: expr.assignable instr.prof.zone
// kind: compile-error
// flags: --lib
prof :: import "std/prof"
f :: fn() {
    @prof.zone(3) {}
}
