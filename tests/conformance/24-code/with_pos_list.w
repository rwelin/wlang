// rules: code.ast.positions macro.loc.rule trap.loc.generated
// kind: trap
// ast.with_pos of a list positions each item: the assert is located at
// the argument, not at the invocation.
ast :: import "std/ast"
m :: fn(e: code) -> code { return ast.with_pos(#quote { x := 1; assert(x == $(e)) }, e) }
main :: fn(sys: *System) -> int {
    @m(  2)
    return 0
}
