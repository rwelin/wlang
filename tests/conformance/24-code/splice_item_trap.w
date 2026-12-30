// rules: code.quote.splice
// kind: compile-error
// Each item of a list splice must suit the list: a statement in an
// argument list traps.
ast :: import "std/ast"
bad :: fn() -> code {
    l := #quote { x := 1 }
    return #quote(f($(..l)))
}
S :: #run ast.format(bad())
main :: fn(sys: *System) -> int { return 0 }
