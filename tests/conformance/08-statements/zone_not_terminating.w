// rules: stmt.term.missing
// kind: compile-error
// flags: --lib
prof :: import "std/prof"
f :: fn() -> int {
    @prof.zone("z") {}
}
