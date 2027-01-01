// rules: decl.tag.value code.ast.tags
// kind: run
// The tags of a declaration are evaluated after the declaration is
// complete, so a type's tag may mention the type: here a typed formatter
// whose parameter is the tagged type, and a tag that holds its size and
// name.
fmt :: import "std/fmt"
ast :: import "std/ast"
io  :: import "std/io"

Shows :: fn($D: type) -> type { return struct { f: fn(w: *io.Writer, d: D) -> Error } }
shows :: fn($D: type, f: fn(w: *io.Writer, d: D) -> Error) -> Shows(D) { return Shows(D).{ f = f } }

#tag shows(Line, show_line)
Line :: struct { n: int }
show_line :: fn(w: *io.Writer, d: Line) -> Error { return fmt.print(w, "line %", d.n) }

Info :: struct { size: int; name: string }
#tag Info.{ size = size_of(Point), name = type_name(Point) }
Point :: struct { x: int; y: int }

show :: fn(w: *io.Writer, d: $D) -> Error {
    S :: ast.type_tag(D, Shows(D))
    if s := S { return s.f(w, d) }
    return io.write_str(w, "?")
}

main :: fn(sys: *System) -> int {
    _ = show(sys.stdout, Line.{ n = 3 })
    _ = show(sys.stdout, 5)
    _ = fmt.print(sys.stdout, "\n")
    I :: ast.type_tag(Point, Info)
    if i := I { _ = fmt.print(sys.stdout, "% %\n", i.size, i.name) }
    return 0
}
