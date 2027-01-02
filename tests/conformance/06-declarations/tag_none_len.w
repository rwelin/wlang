// rules: decl.tag.value code.ast.tags type.opt.niche type.zero.bits
// kind: run
// A `none` of an optional string (whose none is a length, not zero bytes)
// in a tag value, and an absent tag of type string, read back as `none`
// at compile time and at run time; so does a field left out of the tag.
fmt :: import "std/fmt"
ast :: import "std/ast"
Info :: struct { n: int; name: ?string; inner: Inner }
Inner :: struct { s: ?string }

#tag Info.{ n = 1, name = none }
Point :: struct { x: int }
Other :: struct { y: int }
#tag Info.{ n = 2, name = "p" }
Named :: struct { z: int }

shape :: fn(i: ?Info) -> string {
    v := i else { return "absent" }
    out := ast.join("n=", v.n)
    if s := v.name { out = ast.join(out, " name=", s) } else { out = ast.join(out, " name=none") }
    if s := v.inner.s { out = ast.join(out, " inner=", len(s)) } else { out = ast.join(out, " inner=none") }
    return out
}

absent :: fn(t: type) -> string {
    if s := ast.type_tag(t, string) { return ast.join("some(", len(s), ")") }
    return "none"
}

CT_P :: #run shape(ast.type_tag(Point, Info))
CT_N :: #run shape(ast.type_tag(Named, Info))
CT_O :: #run absent(Other)

// shape at run time
put :: fn(w: *fmt.Writer, i: ?Info) {
    v := i else {
        _ = fmt.print(w, "absent\n")
        return
    }
    _ = fmt.print(w, "n=%", v.n)
    if s := v.name { _ = fmt.print(w, " name=%", s) } else { _ = fmt.print(w, " name=none") }
    if s := v.inner.s { _ = fmt.print(w, " inner=%\n", len(s)) } else { _ = fmt.print(w, " inner=none\n") }
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n", CT_P, CT_N, CT_O)
    P :: ast.type_tag(Point, Info)
    N :: ast.type_tag(Named, Info)
    put(sys.stdout, P)
    put(sys.stdout, N)
    S :: ast.type_tag(Other, string)
    if s := S { _ = fmt.print(sys.stdout, "run some(%)\n", len(s)) } else { _ = fmt.print(sys.stdout, "run none\n") }
    return 0
}
