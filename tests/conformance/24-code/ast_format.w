// rules: code.ast.format code.ast.map
// kind: run
// Canonical text: spacing, blocks, literals, parentheses.
ast :: import "std/ast"
fmt :: import "std/fmt"

lines :: fn() -> code {
    b := ""
    xs := [_]code.{
        #quote(f( a,b )[ i ].x.*),
        #quote(a + b * c - (d - e)),
        #quote((a + b) * c),
        #quote(a - (b - c)),
        #quote(-(a + b) + !c + ~d + &e),
        #quote(0x1F + 1_000 + 1.5e3 + 'x' + '\n' + "a\"b\t"),
        #quote(`raw\n` + true + false + none),
        #quote(.{ x = 1, y = 2 }),
        #quote(Point.{ 1, 2 }),
        #quote([]int.{}),
        #quote(xs[1..] + xs[..n] + xs[a..b]),
        #quote(*u8),
        #quote(?[]*T),
        #quote([4]u8),
        #quote(fn(a: int, b: ..string) -> (int, bool)),
        #quote(struct { pub x: f64; y: f64 }),
        #quote(enum u8 { red = 1; green }),
        #quote(union { circle: f64; empty }),
        #quote(#run g(1)),
        #quote(@m.n(1, 2)),
        #quote(cast(T, x) + .red),
    }
    for x in xs { b = ast.join(b, ast.format(x), "\n") }
    stmts := #quote {
        x := 1
        y: int = 2
        z, w = w, z
        x += 1
        if x > 1 { return } else if x < 0 { f() } else {}
        for i in 0..10 { continue }
        for &v, i in vs { v.* = i }
        outer: while true { break outer }
        switch v { case .a, .b: f(); else: }
        defer close(f)
        assert(x > 0, "bad %", x)
        K :: 3
        @prof.zone("z") { work() }
    }
    for i in 0..ast.count(stmts) { b = ast.join(b, ast.format(ast.at(stmts, i)), "\n") }
    return ast.value(b)
}


main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%", @lines())
    return 0
}
