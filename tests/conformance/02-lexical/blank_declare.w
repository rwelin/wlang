// rules: lex.ident.blank decl.blank.no_conflict stmt.assign.discard
// kind: run
fmt :: import "std/fmt"
two :: fn() -> (int, int) { return 1, 2 }
g :: fn(_: int, _: int) -> int { return 3 }
main :: fn(sys: *System) -> int {
    _ = 5
    _ = "again"
    _, b := two()
    a, _ := two()
    xs := [_]int.{ 7, 8 }
    _ = fmt.print(sys.stdout, "% % % %\n", a, b, len(xs), g(1, 2))
    return 0
}
