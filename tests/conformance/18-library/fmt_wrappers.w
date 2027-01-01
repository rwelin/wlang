// rules: std.fmt.wrappers std.fmt.write_any
// kind: run
// the formatting wrappers, each inside brackets, and sprint
fmt :: import "std/fmt"
str :: import "std/str"

Point :: struct { x: int; y: int }

write_point :: fn(w: *fmt.Writer, v: any) -> Error {
    p := from_any(Point, v)
    return fmt.print(w, "<%;%>", p.x, p.y)
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    small: i8 = -128
    big: u64 = 0xFFFF_FFFF_FFFF_FFFF
    _ = fmt.print(w, "[%][%][%][%][%]\n", fmt.hex(255), fmt.hex(-26), fmt.hex(0), fmt.hex(small), fmt.hex(big))
    _ = fmt.print(w, "[%][%][%]\n", fmt.hex_width(10, 4), fmt.hex_width(0x12345, 2), fmt.hex_width(-1, 3))
    b := [4]u8.{ 0, 0x0F, 0xF0, 0xFF }
    _ = fmt.print(w, "[%][%]\n", fmt.hex_bytes(b[..]), fmt.hex_bytes(b[..0]))
    _ = fmt.print(w, "[%][%][%][%]\n", fmt.pad(5, 42), fmt.pad(-5, 42), fmt.pad(3, "héllo"), fmt.pad(4, "é"))
    _ = fmt.print(w, "[%][%][%]\n", fmt.pad(6, fmt.hex(255)), fmt.pad(-7, true), fmt.pad(0, ""))
    _ = fmt.print(w, "[%][%][%][%]\n", fmt.fixed(3.14159, 2), fmt.fixed(2.675, 2), fmt.fixed(0.125, 2), fmt.fixed(0.375, 2))
    _ = fmt.print(w, "[%][%][%][%]\n", fmt.fixed(-1.5, 0), fmt.fixed(2.5, 0), fmt.fixed(-0.001, 2), fmt.fixed(-0.0, 1))
    _ = fmt.print(w, "[%][%][%]\n", fmt.fixed(0.1, 30), fmt.fixed(1e22, 1), fmt.fixed(5e-324, 3))
    _ = fmt.print(w, "[%][%][%]\n", fmt.fixed(0.0 / 0.0, 2), fmt.fixed(1.0 / 0.0, 2), fmt.fixed(-1.0 / 0.0, 0))
    f: f32 = 0.1
    g: f32 = 16777217.0
    _ = fmt.print(w, "[%][%][%]\n", f, g, cast(f64, f))
    _ = fmt.print(w, "%\n", fmt.quoted("a\"b\\c\n\t\r\0\x01\x1f\x7f é"))
    p := Point.{ x = 1, y = -2 }
    _ = fmt.print(w, "[%]\n", fmt.custom(to_any(&p), write_point))
    s, err := fmt.sprint(sys.alloc, "% and % = %%", 1, fmt.hex(16))
    _ = fmt.print(w, "% [%]\n", err, s)
    str.free(sys.alloc, s)
    return 0
}
