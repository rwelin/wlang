// A macro's failure names the macro and the error.
ast :: import "std/ast"
enums :: import "std/enums"

NotAName :: error "not a name"

name_of :: fn(e: code) -> (code, Error(ast.Failure)) {
    if ast.node(e).ident == none { return ast.absent(), NotAName, ast.Failure.{ at = e, note = "pass a name" } }
    return e, ok
}

Point :: struct { x: int }
@enums.to_string(Point, point_name)

main :: fn(sys: *System) -> int { return @name_of(1 + 2) }
