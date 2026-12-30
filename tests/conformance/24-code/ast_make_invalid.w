// rules: code.ast.valid
// kind: compile-error
// ast.make requires a valid node: a compile-time trap.
ast :: import "std/ast"
bad :: fn(name: string) -> code { return ast.make(ast.Node.ident(name)) }
S :: #run ast.format(bad("while"))
main :: fn(sys: *System) -> int { return 0 }
