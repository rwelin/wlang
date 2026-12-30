// rules: macro.splice.category macro.insert.operand
// kind: compile-error
// A statement does not suit an operand position (#insert).
ast :: import "std/ast"
S :: #run ast.at(#quote { return 1 }, 0)
main :: fn(sys: *System) -> int {
    return 1 + #insert S
}
