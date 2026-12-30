// rules: macro.call.args
// kind: run
// A ..code parameter receives the remaining arguments' codes.
ast :: import "std/ast"
fmt :: import "std/fmt"
sum :: fn(first: code, rest: ..code) -> code {
    r := first
    for e in rest { r = #quote($(r) + $(e)) }
    return r
}
names :: fn(rest: ..code) -> code {
    return ast.value(ast.join(len(rest), ":", ast.format(ast.list(..rest))))
}
main :: fn(sys: *System) -> int {
    a := 1
    _ = fmt.print(sys.stdout, "% % % %\n", @sum(a), @sum(a, 2, a * 10), @names(), @names(x, y.z))
    return 0
}
