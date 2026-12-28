// rules: type.int.div type.int.wrap type.int.bitwise type.int.shift type.int.checked type.int.twos type.float.ieee type.float.notrap type.float.neg stmt.assign.compound expr.op.types
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    a := 17
    b := 5
    _ = fmt.print(w, "% % % % %\n", a + b, a - b, a * b, a / b, a % b)
    _ = fmt.print(w, "% % % %\n", -a / b, -a % b, a / -b, a % -b)
    _ = fmt.print(w, "% % % % %\n", a & b, a | b, a ^ b, a << 2, a >> 1)
    _ = fmt.print(w, "% %\n", -a >> 1, ~a)
    u: u8 = 250
    _ = fmt.print(w, "% % %\n", u +% 10, u -% 255, u *% 3)
    v: u32 = 0xFFFF_FFFF
    _ = fmt.print(w, "% %\n", v >> 4, v << 28)
    i: i8 = -128
    _ = fmt.print(w, "% %\n", i, i -% 1)
    x := 7
    x += 3
    x -= 1
    x *= 2
    x /= 3
    x %= 4
    x <<= 3
    x >>= 1
    x |= 1
    x &= 0xD
    x ^= 0x10
    _ = fmt.print(w, "x=%\n", x)
    _ = fmt.print(w, "% % %\n", min(3, -2), max(3, -2), abs(-7))
    s, okk := add_checked(9223372036854775807, 1)
    _ = fmt.print(w, "% %\n", s, okk)
    m, okm := mul_checked(cast(i32, 65536), cast(i32, 2))
    _ = fmt.print(w, "% %\n", m, okm)
    f := 1.5
    g := 0.25
    _ = fmt.print(w, "% % % % %\n", f + g, f - g, f * g, f / g, -f)
    _ = fmt.print(w, "% % %\n", 1.0 / 0.0, -1.0 / 0.0, 0.1 + 0.2)
    _ = fmt.print(w, "% % % %\n", a < b, a <= b, a > b, a >= b)
    _ = fmt.print(w, "% %\n", a == 17, a != 17)
    return 0
}
