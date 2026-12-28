// rules: expr.untyped.char expr.expected.positions
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    s := "ab"
    a : u16 = 'é'
    _ = fmt.print(sys.stdout, "% % %\n", s[0] == 'a', a, s[1] - 'a')
    return 0
}
