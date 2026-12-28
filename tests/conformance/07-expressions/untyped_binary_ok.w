// rules: expr.untyped.def expr.untyped.binary expr.untyped.default expr.expected.positions
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a : u8 = 100 + 100 + 55
    b : i8 = -(100 + 27) - 1
    c : f32 = 1.5 * 0.5
    d := 7 / 2
    e := 7.0 / 2.0
    f := 'a'
    g : u16 = 'a' + 1
    _ = fmt.print(sys.stdout, "% % % % % % %\n", a, b, c, d, e, f, g)
    _ = fmt.print(sys.stdout, "% % %\n", type_name(type_of(d)), type_name(type_of(e)), type_name(type_of(f)))
    return 0
}
