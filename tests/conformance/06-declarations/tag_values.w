// rules: decl.tag.form decl.tag.value decl.tag.inert code.ast.tags code.ast.decl_of
// kind: run
// Tags before a declaration, fields, members and variants, several on one
// item, read by type and index; the first tag of the requested type wins.
fmt :: import "std/fmt"
ast :: import "std/ast"
Label :: struct { text: string }
label :: fn(s: string) -> Label { return Label.{ text = s } }
Hidden :: struct {}

#tag label("point")
#tag 7
#tag label("second")
Point :: struct {
    x: int
    #tag label("y axis")
    #tag Hidden.{}
    y: int
}
Color :: enum { red; #tag 3; green }
Shape :: union { #tag label("round"); circle: f64; empty }

report :: fn(t: type, c: type, s: type) -> string {
    out := ""
    if l := ast.type_tag(t, Label) { out = ast.join(out, l.text, " ") }
    if n := ast.type_tag(t, int) { out = ast.join(out, n, " ") }
    if ast.type_tag(t, Hidden) == none { out = ast.join(out, "- ") }
    for i in 0..2 {
        if l := ast.field_tag(t, i, Label) { out = ast.join(out, i, ":", l.text, " ") }
    }
    if ast.field_tag(t, 1, Hidden) != none { out = ast.join(out, "hidden ") }
    if m := ast.member_tag(c, 1, int) { out = ast.join(out, m, " ") }
    if ast.member_tag(c, 0, int) == none { out = ast.join(out, "- ") }
    if l := ast.variant_tag(s, 0, Label) { out = ast.join(out, l.text, " ") }
    return ast.join(out, ast.present(ast.decl_of(t)), " ", ast.present(ast.decl_of(int)))
}
R :: #run report(Point, Color, Shape)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", R)
    return 0
}
