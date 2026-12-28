// rules: type.string.construct type.string.utf8 std.core.api
// kind: run
fmt :: import "std/fmt"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    good := [_]u8.{ 0x68, 0xC3, 0xA9 }
    bad := [_]u8.{ 0x68, 0xFF }
    s, e1 := str.from_bytes(sys.alloc, good[..])
    _, e2 := str.from_bytes(sys.alloc, bad[..])
    _ = fmt.print(sys.stdout, "% % % %\n", s, len(s), e1, e2)
    good[0] = 0x6A               // from_bytes copied: s is unchanged
    _ = fmt.print(sys.stdout, "%\n", s)
    str.free(sys.alloc, s)
    return 0
}
