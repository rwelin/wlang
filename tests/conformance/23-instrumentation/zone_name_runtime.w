// rules: instr.prof.zone macro.call.args
// kind: compile-error
// flags: --lib
// The name must be known at compile time (E0486 at the argument).
prof :: import "std/prof"
f :: fn(s: string) {
    @prof.zone(s) {}
}
g :: fn(s: string) {
    @prof.count(s)
}
