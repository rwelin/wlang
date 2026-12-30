// rules: code.ast.format code.ast.parse
// kind: run
// The canonical text parses back to an equal tree.
ast :: import "std/ast"
fmt :: import "std/fmt"

back :: fn(c: code, list: bool) -> bool {
    t := ast.format(c)
    p, err := ast.parse_expr(t)
    if list { p, err = ast.parse_list(t) }
    return err == ok && ast.equal(p, c)
}

all :: fn() -> code {
    return ast.value(ast.join(
        back(#quote(a - (b - c) * -(d + e)), false),
        back(#quote((f(x))[1..].y.*), false),
        back(#quote(fn(a: int, b: ..string) -> (r: int) { return a }), false),
        back(#quote(.{ x = 1, y = "s\n" }), false),
        back(#quote { x := 1; if x > 0 { g(x) } else { h() }; for i in 0..n {} }, true),
        back(#quote { switch v { case .a: f(); else: } }, true),
        back(#quote { K :: struct { x: int; pub y: []u8 } }, true)))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @all())
    return 0
}
