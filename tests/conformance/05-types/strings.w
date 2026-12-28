// rules: type.string.len type.string.index type.string.slice type.string.iter type.string.eq std.core.api
// kind: run
fmt :: import "std/fmt"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    s := "héllo, wörld"
    _ = fmt.print(w, "% %\n", len(s), s[0])
    _ = fmt.print(w, "[%] [%]\n", s[0..3], s[7..])
    _ = fmt.print(w, "% %\n", s == "héllo, wörld", s != "x")
    _ = fmt.print(w, "% % %\n", str.compare("abc", "abd"), str.compare("b", "a"), str.compare("x", "x"))
    if i := str.find(s, "wör") { _ = fmt.print(w, "found at %\n", i) }
    if i := str.find(s, "xyz") { _ = fmt.print(w, "bad %\n", i) } else { _ = fmt.print(w, "not found\n") }
    _ = fmt.print(w, "%\n", str.starts_with(s, "hé"))
    for c, i in "aé€😀" { _ = fmt.print(w, "% % |", i, c) }
    _ = fmt.print(w, "\n")
    r, n := str.decode("€x", 0)
    _ = fmt.print(w, "% %\n", r, n)
    c, err := str.clone(sys.alloc, s[7..])
    if err != ok { return 1 }
    defer str.free(sys.alloc, c)
    _ = fmt.print(w, "%\n", c)
    b := [3]u8.{ 0x61, 0xC3, 0xA9 }
    t, err2 := str.from_bytes(sys.alloc, b[..])
    if err2 != ok { return 1 }
    _ = fmt.print(w, "% %\n", t, len(t))
    str.free(sys.alloc, t)
    bad := [2]u8.{ 0xC3, 0x28 }
    _, err3 := str.from_bytes(sys.alloc, bad[..])
    _ = fmt.print(w, "%\n", err3)
    empty := ""
    _ = fmt.print(w, "[%] %\n", empty, len(empty))
    return 0
}
