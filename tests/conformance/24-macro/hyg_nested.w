// rules: macro.hyg.nested macro.splice.nested
// kind: run
// ast.ident in an invocation that is itself spliced code takes the
// context of that invocation's callee name: here, of outer's quote.
ast :: import "std/ast"
fmt :: import "std/fmt"
get_v :: fn() -> code { return #quote($(ast.ident("v")) + 1) }
outer :: fn(dst: code) -> code {
    return #quote {
        v := 41
        $(dst) = @get_v()
    }
}
main :: fn(sys: *System) -> int {
    v := 1
    r := 0
    @outer(r)
    s := @get_v()
    _ = fmt.print(sys.stdout, "% %\n", r, s)
    return 0
}
