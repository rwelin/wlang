// rules: instr.prof.zoned macro.fail.report
// kind: compile-error
// flags: --lib
// The argument of @prof.zoned must be a function literal with a body
// (E0921 at it).
prof :: import "std/prof"
h :: fn(x: int) -> int { return x }
g :: @prof.zoned("g", h)
F :: @prof.zoned("F", fn(x: int) -> int)
