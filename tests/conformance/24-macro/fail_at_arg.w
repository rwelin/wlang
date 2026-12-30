// rules: macro.fail.report
// kind: compile-error
// A failure with an `at` is reported there.
ast :: import "std/ast"
NotInt :: error "not an integer literal"
lit :: fn(e: code) -> (code, Error(ast.Failure)) {
    if ast.node(e).int_lit == none {
        return ast.absent(), NotInt, ast.Failure.{ at = e, note = "expected an integer literal" }
    }
    return e, ok
}
main :: fn(sys: *System) -> int {
    a := @lit(1)
    b := @lit(  a + 1)
    return 0
}
