// rules: err.detail.value fn.placeholder.where
// kind: run
// a return without a detail operand gives the zero detail, also on failure
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub line: int; pub name: string; pub flag: bool }
f :: fn(x: int) -> (int, Error(D)) {
    if x == 1 { return _, Bad }
    if x == 2 { return _, Bad, D.{ line = 2, name = "two", flag = true } }
    return x, ok
}
main :: fn(sys: *System) -> int {
    _, e1, d1 := f(1)
    _, e2, d2 := f(2)
    _ = fmt.print(sys.stdout, "% % \"%\" %\n", e1, d1.line, d1.name, d1.flag)
    _ = fmt.print(sys.stdout, "% % \"%\" %\n", e2, d2.line, d2.name, d2.flag)
    _, e1, d1 = f(1)
    _ = fmt.print(sys.stdout, "% % \"%\" %\n", e1, d1.line, d1.name, d1.flag)
    return 0
}
