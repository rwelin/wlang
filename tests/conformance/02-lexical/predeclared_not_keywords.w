// rules: lex.keyword.list decl.shadow.local
// kind: run
// int, string, type, any, len, ok are predeclared identifiers, not keywords:
// a local may shadow them
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    len := 3
    ok := "fine"
    any := true
    _ = fmt.print(sys.stdout, "% % %\n", len, ok, any)
    return 0
}
