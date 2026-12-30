// rules: lex.comment.doc code.ast.tags
// kind: run
// ast.doc reads the comment lines directly above an item, above its tags;
// a blank line ends the run.
fmt :: import "std/fmt"
ast :: import "std/ast"

// Not part of it: the blank line below ends this run.

// A point.
//   Indented.
#tag 1
Point :: struct {
    // The horizontal position.
    x: int
    y: int      // a trailing comment is not a doc comment
}
// The colours.
Color :: enum {
    //No space.
    red
}
Bare :: struct {}

show :: fn(c: code) -> string {
    if d := ast.doc(c) { return ast.join("[", d, "]") }
    return "none"
}
docs :: fn(p: type, c: type, b: type) -> string {
    d := ast.node(ast.decl_of(p)).const_decl
    fs := ast.node(unwrap(d).value).struct_type
    e := ast.node(ast.decl_of(c)).const_decl
    ms := ast.node(unwrap(e).value).enum_type
    return ast.join(show(ast.decl_of(p)), " ", show(ast.at(unwrap(fs), 0)), " ", show(ast.at(unwrap(fs), 1)), " ",
        show(ast.decl_of(c)), " ", show(ast.at(unwrap(ms).members, 0)), " ", show(ast.decl_of(b)), " ", show(#quote(x)))
}
R :: #run docs(Point, Color, Bare)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", R)
    return 0
}
