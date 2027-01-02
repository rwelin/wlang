// rules: err.trace.push macro.loc.rule
// kind: run
// the site of a return in spliced code: the invocation's @ for one from
// a quote, the argument's position for one that ast.with_pos placed
ast :: import "std/ast"
errors :: import "std/errors"
fmt :: import "std/fmt"

Bad :: error "bad"

f :: fn() -> Error { return Bad }

ret :: fn(e: code) -> code { return #quote { return $(e) } }
ret_at :: fn(e: code) -> code { return ast.with_pos(#quote { return $(e) }, e) }

quoted :: fn(n: int) -> Error {
    if n > 0 { @ret(f()) }
    return ok
}

placed :: fn(n: int) -> Error {
    if n > 0 { @ret_at(    f()) }
    return ok
}

show :: fn(w: *fmt.Writer) {
    buf: [8]errors.Entry
    es, _ := errors.trace(buf[..])
    for x in es { _ = fmt.print(w, "% % %:%\n", x.kind, x.function, x.loc.line, x.loc.col) }
    _ = fmt.print(w, "--\n")
}

main :: fn(sys: *System) -> int {
    e1 := quoted(1)
    if e1 != ok { show(sys.stdout) }
    e2 := placed(1)
    if e2 != ok { show(sys.stdout) }
    return 0
}
