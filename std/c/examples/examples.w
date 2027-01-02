// The examples of std/c, shown in its reference (std/STYLE.md §11).
c :: import "std/c"
mem :: import "std/mem"

test "example: c.cstring" (sys: *System) {
    s, err := c.cstring(sys.alloc, "hi")
    assert(err == ok)
    defer mem.free_slice(sys.alloc, s)
    assert(len(s) == 3 && s[0] == 'h' && s[1] == 'i' && s[2] == 0)
}
