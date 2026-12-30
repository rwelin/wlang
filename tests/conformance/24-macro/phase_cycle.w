// rules: macro.phase.cycle
// kind: compile-error
// An expansion that needs the constant it produces.
ast :: import "std/ast"
K :: @plus_one()
plus_one :: fn() -> code { return ast.value(K + 1) }
main :: fn(sys: *System) -> int { return K }
