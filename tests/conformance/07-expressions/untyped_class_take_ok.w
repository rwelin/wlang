// rules: expr.untyped.class expr.untyped.char expr.untyped.int
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a : u8 = 'a' + 1
    b : rune = 'a'
    c : f32 = 1 + 0.5
    d : i16 = ('z' - 'a') * 100
    _ = fmt.print(sys.stdout, "% % % %\n", a, b, c, d)
    return 0
}
