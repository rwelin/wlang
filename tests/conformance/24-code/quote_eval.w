// rules: code.quote.expr code.quote.eval code.quote.syntax code.type.def
// kind: run
// A quote's unquote operands are evaluated once each, left to right; the
// quoted text itself is not checked (its names are never looked up).
ast :: import "std/ast"
fmt :: import "std/fmt"

next :: fn(n: *int) -> int {
    n.* = n.* + 1
    return n.*
}

order :: fn(c: code) -> code {
    n := 0
    return #quote($(next(&n)) * $(c) + undefined_name($(next(&n))) - $(next(&n)))
}

zero :: fn() -> code {
    c: code
    return c
}

A :: #run ast.format(order(#quote(z)))
B :: #run ast.format(#quote(not_declared.anywhere(1, "two")))
C :: #run ast.category(zero()) == .absent && ast.format(zero()) == ""

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n", A, B, C)
    return 0
}
