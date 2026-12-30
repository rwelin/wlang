// rules: macro.splice.category stmt.expr.call
// kind: run
// Statement position: absent, an expression, a statement, a list of
// statements and declarations (no scope is opened).
ast :: import "std/ast"
fmt :: import "std/fmt"

nothing :: fn(e: code) -> code { return ast.absent() }
say :: fn(w: code, s: string) -> code { return #quote(fmt.print($(w), "%\n", $(s))) }
inc :: fn(v: code) -> code { return #quote { $(v) += 1 } }
decl :: fn() -> code { return #quote { $("made") := 40; $("K") :: 2 } }

main :: fn(sys: *System) -> int {
    w := sys.stdout
    @nothing(undefined_name)
    _ = @say(w, "said")
    n := 1
    @inc(n)
    @decl()
    made += K
    _ = fmt.print(w, "% %\n", n, made)
    return 0
}
