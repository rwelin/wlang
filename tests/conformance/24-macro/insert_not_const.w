// rules: macro.insert.operand
// kind: compile-error
// The operand of #insert is a compile-time evaluation: an error there is
// reported at the operand.
ast :: import "std/ast"
boom :: fn() -> code {
    xs := [2]int.{ 1, 2 }
    i := 2
    return ast.int_lit(cast(u64, xs[i]))
}
main :: fn(sys: *System) -> int {
    return #insert boom()
}
