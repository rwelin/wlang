// rules: type.string.eq
// kind: run
fmt :: import "std/fmt"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    c, err := str.clone(sys.alloc, "abc")
    if err != ok { return 1 }
    defer str.free(sys.alloc, c)
    e := ""
    _ = fmt.print(w, "% % % %\n", c != "abc", c == "abc", c != "abd", c == "abd")
    _ = fmt.print(w, "% % % %\n", c != "ab", e != "", e == "", "x"[0..0] != e)
    return 0
}
