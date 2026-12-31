// rules: fn.contract.pure instr.prof.count
// kind: compile-error
// flags: --lib
prof :: import "std/prof"
g :: fn(p: *int) -> int {
    p.* = 1
    return 1
}
f :: fn(p: *int) {
    @prof.count("c", g(p))
}
