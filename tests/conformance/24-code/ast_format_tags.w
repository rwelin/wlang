// rules: code.ast.format decl.tag.form code.quote.list code.ast.decl_of
// kind: run
// Tags are written as items `#tag E;` before the item they apply to, and
// the canonical text parses back into an equal tree.
ast :: import "std/ast"
fmt :: import "std/fmt"
#tag "doc"
#tag 7
X :: struct { #tag 1; f: int; g: bool }
E :: enum { #tag 2; a; b }
U :: union { #tag 3; v: int; empty }
texts :: fn() -> code {
    q := #quote {
        #tag 5
        Y :: struct { #tag 'c'; f: int }
    }
    t := ast.format(q)
    back, err := ast.parse_list(t)
    same := err == ok && ast.equal(back, q)
    b := ast.join(t, "\n", ast.format(ast.decl_of(X)), "\n", ast.format(ast.decl_of(E)), "\n")
    b = ast.join(b, ast.format(ast.decl_of(U)), "\n", same, "\n")
    return ast.value(b)
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%", @texts())
    return 0
}
