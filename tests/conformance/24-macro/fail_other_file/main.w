// A failure whose `at` is in another file (a declaration of another
// module) is located at the invocation (macro.loc.rule).
ast :: import "std/ast"
shapes :: import "shapes"
NoGood :: error "no good"
reject :: fn($T: type) -> (code, Error(ast.Failure)) {
    return ast.absent(), NoGood, ast.Failure.{ at = ast.decl_of(T) }
}
main :: fn(sys: *System) -> int {
    x := 1
    @reject(shapes.Shape)
    return x
}
