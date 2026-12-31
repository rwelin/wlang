// --lint-trace=NAME: the queries of a lint and their answers.
ast  :: import "std/ast"
diag :: import "std/diag"
lint :: import "std/lint"
fmt  :: import "std/fmt"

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
log :: fn(out: *fmt.Writer) { _ = fmt.print(out, "x\n") }

main :: fn(sys: *System) -> int { return 0 }
