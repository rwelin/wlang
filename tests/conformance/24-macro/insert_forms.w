// rules: macro.insert.operand macro.fail.report
// kind: run
// #insert of a code value, of a call returning code, and of a call
// returning (code, Error(D)), in expression and statement position.
ast :: import "std/ast"
fmt :: import "std/fmt"
ONE :: #quote(1)
add :: fn(n: int) -> code { return #quote { $(ast.ident("total")) += $(n) } }
safe :: fn(s: string) -> (code, Error(ast.ParseDetail)) { return ast.parse_expr(s) }
main :: fn(sys: *System) -> int {
    total := #insert ONE
    #insert add(10)
    #insert ast.parse_list("total *= 2\ntotal += 1")
    x := #insert safe("total * 2")
    _ = fmt.print(sys.stdout, "% %\n", total, x)
    return 0
}
