// rules: code.type.def code.value.immutable
// kind: run
// The zero value of code is the absent code; operations that build code
// return new values and leave their operands unchanged.
ast :: import "std/ast"
fmt :: import "std/fmt"

Holder :: struct { c: code }

check :: fn() -> code {
    h := Holder.{}
    l := ast.list()
    l2 := ast.push(l, #quote(x))
    l3 := ast.concat(l2, l2)
    _ = ast.push(l3, #quote(y))
    return ast.value(ast.join(ast.category(h.c) == .absent, " ", ast.count(l), " ", ast.count(l2), " ", ast.count(l3), " ", ast.format(l3)))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @check())
    return 0
}
