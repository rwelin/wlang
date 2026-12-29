// rules: expr.untyped.def expr.expected.positions expr.untyped.fit
// kind: run
// the expected type reaches the literal through unary - and ~
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a : u8 = ~0
    b : i8 = -128
    c : u8 = ~(1 + 1)
    d := ~0
    e : u16 = ~'a'
    f : u32 = ~0 >> 4
    _ = fmt.print(sys.stdout, "% % % % % %\n", a, b, c, d, e, f)
    return 0
}
