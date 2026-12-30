// rules: macro.call.block macro.call.args
// kind: run
// A trailing block is the last code of a ..code parameter.
ast :: import "std/ast"
fmt :: import "std/fmt"
io :: import "std/io"
all :: fn(parts: ..code) -> code {
    l := ast.list()
    for p in parts {
        if ast.category(p) == .expr { l = ast.push(l, ast.make(ast.Node.expr_stmt(p))) } else { l = ast.push(l, p) }
    }
    return l
}
say :: fn(w: *io.Writer, s: string) { _ = fmt.print(w, "%\n", s) }
main :: fn(sys: *System) -> int {
    w := sys.stdout
    @all(say(w, "a"), say(w, "b")) { say(w, "block") }
    return 0
}
