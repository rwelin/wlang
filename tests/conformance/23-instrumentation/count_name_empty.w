// rules: instr.prof.count macro.fail.report
// kind: compile-error
// flags: --lib
// An empty name is a failure at the invocation; so are two amounts.
prof :: import "std/prof"
f :: fn() {
    @prof.count("")
}
g :: fn() {
    @prof.count("c", 1, 2)
}
h :: fn() {
    @prof.zone("") {}
}
