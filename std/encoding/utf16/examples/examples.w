// The examples of std/encoding/utf16, shown in its reference (std/STYLE.md §11).
utf16 :: import "std/encoding/utf16"
str   :: import "std/str"
mem   :: import "std/mem"

test "example: utf16" (sys: *System) {
    units, err := utf16.encode(sys.alloc, "a\u{1F600}")
    assert(err == ok && len(units) == 3 && units[1] == 0xD83D)
    s, e2 := utf16.decode(sys.alloc, units)
    assert(e2 == ok && s == "a\u{1F600}")
    str.free(sys.alloc, s)
    mem.free_slice(sys.alloc, units)
}
