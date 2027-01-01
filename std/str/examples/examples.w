// The examples of std/str, shown in its reference (std/STYLE.md §11).
str :: import "std/str"

test "example: str" (sys: *System) {
    s, err := str.clone(sys.alloc, "héllo")
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(len(s) == 6 && str.starts_with(s, "hé") && unwrap(str.find(s, "llo")) == 3)
    r, size := str.decode(s, 1)
    assert(r == 'é' && size == 2)
}

test "example: str.from_bytes" (sys: *System) {
    bad := [3]u8.{ 'a', 0xFF, 'b' }
    _, err, d := str.from_bytes(sys.alloc, bad[..])
    assert(err == str.InvalidUtf8 && d.offset == 1)
}

test "example: str.builder" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    for i in 0..3 {
        err := str.append_int(&b, i)
        if err == ok { err = str.append(&b, ",") }
        assert(err == ok)
    }
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "0,1,2,")
}

test "example: str.parse_int" {
    v, err := str.parse_int("-42", 10)
    assert(err == ok && v == -42)
    x, e2 := str.parse_int("ff", 16)
    assert(e2 == ok && x == 255)
    _, e3, d := str.parse_int("12x", 10)
    assert(e3 == str.InvalidData && d.offset == 2)
}

test "example: str.parse_float" {
    x, err := str.parse_float("2.5e-3")
    assert(err == ok && x == 0.0025)
    _, e2, d := str.parse_float("1e999")
    assert(e2 == str.LimitExceeded && d.offset == 0)
}

test "example: str.show" (sys: *System) {
    _, err, d := str.parse_uint("12a", 10)
    if err != ok {
        e := str.show(sys.stdout, err, d)       // "byte 2: expected a digit or the end"
        assert(e == ok)
    }
}

test "example: str.split" {
    it := str.split("a,b,,c", ",")
    n := 0
    while piece := str.split_next(&it) { n += 1 }
    assert(n == 4)
}

test "example: str.cut" {
    key, value, found := str.cut("name=W", "=")
    assert(found && key == "name" && value == "W")
}

test "example: str.lines" {
    it := str.lines("one\r\ntwo\n")
    n := 0
    while line := str.lines_next(&it) { n += len(line) }
    assert(n == 6)
}
