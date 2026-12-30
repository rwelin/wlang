// rules: macro.splice.category macro.call.meaning macro.call.args macro.splice.check
// kind: run
// Expression and type positions; code parameters receive the argument's
// syntax, other parameters are evaluated at compile time.
ast :: import "std/ast"
fmt :: import "std/fmt"

twice :: fn(e: code) -> code { return #quote($(e) + $(e)) }
rep :: fn(n: int, e: code) -> code {
    r := e
    for i in 1..n { r = #quote($(r) * $(e)) }
    return r
}
ty :: fn(wide: bool) -> code {
    if wide { return #quote(i64) }
    return #quote(i8)
}

main :: fn(sys: *System) -> int {
    x := 3
    y := @twice(x * 2)
    z := @rep(1 + 2, x)
    w: @ty(false) = 100
    _ = fmt.print(sys.stdout, "% % % %\n", y, z, w, size_of(@ty(true)))
    return 0
}
