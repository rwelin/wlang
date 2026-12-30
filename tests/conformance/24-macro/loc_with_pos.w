// rules: code.ast.positions macro.loc.rule trap.loc.generated
// kind: trap
// ast.with_pos gives synthetic code a direct position.
ast :: import "std/ast"
each :: fn(f: code, args: ..code) -> code {
    l := ast.list()
    for a in args { l = ast.push(l, ast.with_pos(ast.at(#quote { assert($(f)($(a)), "fails") }, 0), a)) }
    return l
}
even :: fn(x: int) -> bool { return x % 2 == 0 }
main :: fn(sys: *System) -> int {
    @each(even,
        2,
        3,
        4)
    return 0
}
