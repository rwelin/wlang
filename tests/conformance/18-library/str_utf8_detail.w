// rules: std.str.utf8_detail
// kind: run
// the detail of InvalidUtf8 is the offset of the first invalid sequence
fmt :: import "std/fmt"
str :: import "std/str"
check :: fn(sys: *System, b: []u8) {
    s, err, d := str.from_bytes(sys.alloc, b)
    v := ""
    e2 := ok
    d2 := str.Utf8Detail.{}
    unsafe { v, e2, d2 = str.view_bytes(b) }
    _ = fmt.print(sys.stdout, "% % % %\n", err == str.InvalidUtf8, d.offset, e2 == err, d2.offset)
    if err == ok { str.free(sys.alloc, s) }
    _ = v
}
main :: fn(sys: *System) -> int {
    a := [3]u8.{ 'a', 'b', 'c' }
    check(sys, a[..])
    b := [4]u8.{ 'a', 0x80, 'c', 0xFF }             // stray continuation byte
    check(sys, b[..])
    c := [5]u8.{ 'h', 0xC3, 0xA9, 0xC0, 0x80 }      // overlong after a valid é
    check(sys, c[..])
    d := [6]u8.{ 'x', 'y', 0xE2, 0x82, 0xAC, 0xE2 } // truncated at the end
    check(sys, d[..])
    e := [4]u8.{ 0xED, 0xA0, 0x80, 'z' }            // surrogate
    check(sys, e[..])
    f := [5]u8.{ 'q', 0xF4, 0x90, 0x80, 0x80 }      // above U+10FFFF
    check(sys, f[..])
    return 0
}
