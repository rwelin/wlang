// rules: type.rune.ops type.rune.scalar
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 'a'
    b := 'b'
    _ = fmt.print(sys.stdout, "% % % % % %\n", a < b, a <= b, a > b, a >= b, a == b, a != b)
    c := cast(rune, cast(u32, a) + 1)
    _ = fmt.print(sys.stdout, "% % %\n", c, size_of(rune), cast(rune, 0x10FFFF) == '\u{10FFFF}')
    return 0
}
