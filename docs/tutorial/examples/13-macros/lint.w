ast  :: import "std/ast"
diag :: import "std/diag"
fmt  :: import "std/fmt"
lint :: import "std/lint"

// A tag type, and a lint: every function tagged Pure must be pure.
Pure :: struct {}
NotPure :: error "a function tagged Pure has effects"

must_be_pure :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if lint.has_tag(v, x, Pure) && !lint.is_pure(v, x) {
            c := unwrap(ast.node(x).const_decl)
            diag.report(d, NotPure, lint.loc(v, c.name), ast.join(ast.name(c.name), " is not pure"))
        }
    }
}

#lint must_be_pure

#tag Pure.{}
area :: fn(w: int, h: int) -> int {
    return w * h
}

#tag Pure.{}
logged_area :: fn(out: *fmt.Writer, w: int, h: int) -> int {
    _ = fmt.print(out, "area of % x %\n", w, h)
    return w * h
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", area(2, 3) + logged_area(sys.stdout, 4, 5))
    return 0
}
