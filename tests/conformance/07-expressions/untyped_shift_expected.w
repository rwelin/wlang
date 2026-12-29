// rules: expr.expected.shift expr.expected.positions
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    n : u8 = 3
    a : u16 = 1 << n
    b := 1 << n
    m : u8 = 200
    c := m << 1
    d : u8 = 1 << 7
    _ = fmt.print(sys.stdout, "% % % %\n", a, b, c, d)
    _ = fmt.print(sys.stdout, "% % %\n", type_name(type_of(a)), type_name(type_of(b)), type_name(type_of(c)))
    return 0
}
