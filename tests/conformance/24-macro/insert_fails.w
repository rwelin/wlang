// rules: macro.insert.operand macro.fail.report
// kind: compile-error
// #insert of a call returning (code, Error(D)) whose error is not ok.
ast :: import "std/ast"
main :: fn(sys: *System) -> int {
    #insert ast.parse_list("x := (")
    return 0
}
