// rules: decl.scope.chain decl.shadow.local decl.order.module
// kind: run
// universe -> module -> function -> blocks; locals may shadow module and
// universe names
fmt :: import "std/fmt"
x :: "module x"
show :: fn(sys: *System, s: string) { _ = fmt.print(sys.stdout, "%\n", s) }
main :: fn(sys: *System) -> int {
    show(sys, x)
    {
        x := "block x"           // shadows the module-scope x
        show(sys, x)
    }
    show(sys, x)
    int := "int as a name"       // shadows the universe name
    show(sys, int)
    show(sys, later)
    return 0
}
later :: "declared after its use"
