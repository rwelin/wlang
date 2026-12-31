lint :: import "std/lint"
ast :: import "std/ast"
diag :: import "std/diag"
fmt :: import "std/fmt"

// A tag type, and a lint that reports every call of a function tagged with it.
Deprecated :: struct { use: string }
CallsDeprecated :: error "calls a deprecated function"

no_deprecated :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) { walk(v, d, x) }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if ast.node(c).call != none {
        if dep := lint.tag(v, lint.callee(v, c), Deprecated) {
            diag.report(d, CallsDeprecated, lint.loc(v, c), ast.join("use ", dep.use))
        }
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

#lint no_deprecated

#tag Deprecated.{ use = "area" }
old_area :: fn(w: int, h: int) -> int { return w * h }
area :: fn(w: int, h: int) -> int { return w * h }

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", old_area(2, 3), area(4, 5))
    return 0
}
