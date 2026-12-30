// rules: code.quote.splice code.quote.list
// kind: run
// List splices of a []code and of a list code, in argument, element,
// statement and case lists; a quote's list items in order.
ast :: import "std/ast"
fmt :: import "std/fmt"

args :: fn(c: code) -> code {
    xs := [3]code.{ #quote(a), c, #quote(b + 1) }
    return #quote(f(0, $(..xs[..]), 9))
}

stmts :: fn() -> code {
    l := #quote { x := 1; y := x * 2 }
    return #quote { pre(); $(..l); post(y) }
}

cases :: fn() -> code {
    cs := #quote { case .a: return 1; case .b: return 2 }
    return #quote { switch v { $(..cs) else: return 0 } }
}

elems :: fn() -> code {
    none_: [0]code
    return #quote(.{ $(..ast.list()), 1, $(..none_[..]) })
}

A :: #run ast.format(args(#quote(c)))
B :: #run ast.format(stmts())
C :: #run ast.format(cases())
D :: #run ast.format(elems())
E :: #run ast.count(stmts())

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n%\n%\n", A, B, C, D, E)
    return 0
}
