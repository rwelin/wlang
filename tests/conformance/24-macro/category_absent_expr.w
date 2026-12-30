// rules: macro.splice.category
// kind: compile-error
// An absent result does not suit an operand position.
ast :: import "std/ast"
none_ :: fn() -> code { return ast.absent() }
main :: fn(sys: *System) -> int {
    return @none_()
}
