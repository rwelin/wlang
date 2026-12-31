// rules: instr.prof.zone instr.prof.count conf.impl.accept
// kind: check
// flags: --lib
// Names are comptime-known strings: constants, and expressions of a
// generic instantiation.
prof :: import "std/prof"
N :: "n"
M :: N
T :: fn($X: type) {
    @prof.zone(type_name(X)) { @prof.count(N, 2) }
}
f :: fn(n: int) -> int {
    T(int)
    @prof.zone(M) {
        if n > 0 { return n }
    }
    @prof.zone("x") { return 0 }
}
