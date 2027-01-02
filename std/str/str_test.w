// The tests of std/str.
io :: import "std/io"

test "search" {
    assert(ends_with("hello", "llo") && ends_with("x", "") && !ends_with("lo", "hello"))
    assert(unwrap(find_last("abcabc", "bc")) == 4 && find_last("abc", "x") == none)
    assert(unwrap(find_last("abc", "")) == 3)
    assert(count("aaaa", "aa") == 2 && count("abc", "x") == 0 && count("a,b,,c", ",") == 3)
    b, a, found := cut("key=value=x", "=")
    assert(b == "key" && a == "value=x" && found)
    b2, a2, f2 := cut("novalue", "=")
    assert(b2 == "novalue" && a2 == "" && !f2)
}

test "trim" {
    assert(trim("  a b\t\r\n") == "a b" && trim("   ") == "" && trim("") == "")
    assert(trim_prefix("prefix.rest", "prefix.") == "rest" && trim_prefix("ab", "abc") == "ab")
    assert(trim_suffix("file.w", ".w") == "file" && trim_suffix("file", ".w") == "file")
}

test "split, fields and lines" {
    want := [4]string.{ "a", "b", "", "c" }
    it := split("a,b,,c", ",")
    n := 0
    while p := split_next(&it) {
        assert(p == want[n])
        n += 1
    }
    assert(n == 4)
    it2 := split("", ",")
    p: Pieces
    of_split(&p, "", ",")
    assert(is(&p, "[]"))
    of_split(&p, "a::", "::")
    assert(is(&p, "[a][]"))
    of_fields(&p, "  one two\tthree \n")
    assert(is(&p, "[one][two][three]"))
    of_fields(&p, "   ")
    assert(is(&p, ""))
    of_lines(&p, "a\r\nb\n\nc")
    assert(is(&p, "[a][b][][c]"))
    of_lines(&p, "x\n")
    assert(is(&p, "[x]"))
    of_lines(&p, "")
    assert(is(&p, ""))
}

test "runes and case" {
    assert(rune_count("héllo, 世界") == 9 && rune_count("") == 0)
    ok_ := [3]u8.{ 0xE4, 0xB8, 0x96 }
    bad := [2]u8.{ 0xE4, 0xB8 }
    assert(valid_utf8(ok_[..]) && !valid_utf8(bad[..]))
    buf: [4]u8
    n := encode_rune(buf[..], 'é')
    assert(n == 2 && buf[0] == 0xC3 && buf[1] == 0xA9)
    n = encode_rune(buf[..], '\u{1F600}')
    assert(n == 4 && buf[0] == 0xF0 && buf[3] == 0x80)
    assert(equal_fold_ascii("Hello", "hELLO") && !equal_fold_ascii("a", "b") && !equal_fold_ascii("a", "ab"))
}

test "allocating functions" (sys: *System) {
    up, e1 := to_upper_ascii(sys.alloc, "héllo")
    assert(e1 == ok && up == "HéLLO")
    free(sys.alloc, up)
    lo, e2 := to_lower_ascii(sys.alloc, "ABC-d")
    assert(e2 == ok && lo == "abc-d")
    free(sys.alloc, lo)
    parts := [3]string.{ "a", "b", "c" }
    j, e3 := join(sys.alloc, parts[..], ", ")
    assert(e3 == ok && j == "a, b, c")
    free(sys.alloc, j)
    j2, e4 := join(sys.alloc, parts[..0], ", ")
    assert(e4 == ok && j2 == "")
    r, e5 := replace(sys.alloc, "a-b-c", "-", "--")
    assert(e5 == ok && r == "a--b--c")
    free(sys.alloc, r)
    r2, e6 := replace(sys.alloc, "aaa", "aa", "b")
    assert(e6 == ok && r2 == "ba")
    free(sys.alloc, r2)
}


test "parse_int and parse_uint" {
    v, err := parse_int("-9223372036854775808", 10)
    assert(err == ok && v == -9223372036854775807 - 1)
    v, err = parse_int("+7fffffffffffffff", 16)
    assert(err == ok && v == 9223372036854775807)
    v, err = parse_int("-0", 10)
    assert(err == ok && v == 0)
    v, err = parse_int("zZ", 36)
    assert(err == ok && v == 35 * 36 + 35)
    _, e, d := parse_int("9223372036854775808", 10)
    assert(e == LimitExceeded && d.offset == 18)
    _, e, d = parse_int("12a", 10)
    assert(e == InvalidData && d.offset == 2)
    _, e, d = parse_int("-", 10)
    assert(e == InvalidData && d.offset == 1)
    _, e, d = parse_int("", 10)
    assert(e == InvalidData && d.offset == 0)
    _, e, d = parse_int(" 1", 10)
    assert(e == InvalidData && d.offset == 0)
    u, e2 := parse_uint("18446744073709551615", 10)
    assert(e2 == ok && u == 0xFFFF_FFFF_FFFF_FFFF)
    u, e2 = parse_uint("1010", 2)
    assert(e2 == ok && u == 10)
    _, e, d = parse_uint("18446744073709551616", 10)
    assert(e == LimitExceeded && d.offset == 19)
    _, e, d = parse_uint("+1", 10)
    assert(e == InvalidData && d.offset == 0)
    _, e, d = parse_uint("12", 2)
    assert(e == InvalidData && d.offset == 1)
}

// Fails unless parse_float(s) has the bits of x (the literal of the same
// text, converted by the compiler).
same :: fn(s: string, x: f64) {
    v, err := parse_float(s)
    if err != ok || bitcast(u64, v) != bitcast(u64, x) {
        panic("parse_float(%): % (%), want %", s, v, err, x)
    }
}

test "parse_float is the float literal conversion" {
    same("0.1", 0.1)
    same("1", 1.0)
    same("-2.5e-3", -2.5e-3)
    same("1.7976931348623157e308", 1.7976931348623157e308)
    same("4.9406564584124654e-324", 4.9406564584124654e-324)
    same("2.4703282292062328e-324", 2.4703282292062328e-324)
    same("2.2250738585072011e-308", 2.2250738585072011e-308)
    same("9007199254740993", 9007199254740993.0)
    same("0.30000000000000004", 0.30000000000000004)
    same("123456789012345678901234567890e-10", 123456789012345678901234567890e-10)
    same("1.00000000000000011102230246251565404236316680908203125", 1.00000000000000011102230246251565404236316680908203125)
    same("1.00000000000000011102230246251565404236316680908203124", 1.00000000000000011102230246251565404236316680908203124)
    same("5e-325", 0.0)
    same("-1e-400", -0.0)
    same(".5", 0.5)
    same("5.", 5.0)
    same("1E+2", 100.0)
    same("1.0e+20", 1.0e20)
    inf, e1 := parse_float("-inf")
    assert(e1 == ok && inf < -1.7976931348623157e308)
    nan, e2 := parse_float("nan")
    assert(e2 == ok && nan != nan)
}

test "parse_float errors" {
    _, e, d := parse_float("1e309")
    assert(e == LimitExceeded && d.offset == 0)
    _, e, d = parse_float("")
    assert(e == InvalidData && d.offset == 0)
    _, e, d = parse_float("-")
    assert(e == InvalidData && d.offset == 1)
    _, e, d = parse_float(".")
    assert(e == InvalidData && d.offset == 1)
    _, e, d = parse_float("1e")
    assert(e == InvalidData && d.offset == 2)
    _, e, d = parse_float("1.5x")
    assert(e == InvalidData && d.offset == 3)
    _, e, d = parse_float("1_0")
    assert(e == InvalidData && d.offset == 1)
    _, e, d = parse_float("infinity")
    assert(e == InvalidData && d.offset == 0)
}

// A Writer that keeps what is written to it in a fixed buffer.
Buf :: struct { b: [64]u8; n: int }
buf_write :: fn(data: any, b: []u8) -> Error {
    w := from_any(Buf, data)
    for c in b {
        w.b[w.n] = c
        w.n += 1
    }
    return ok
}
buf_write_str :: fn(data: any, s: string) -> Error {
    w := from_any(Buf, data)
    for i in 0..len(s) {
        w.b[w.n] = s[i]
        w.n += 1
    }
    return ok
}

test "show" {
    b: Buf
    w := Writer.{ data = to_any(&b), write = buf_write, write_str = buf_write_str }
    err := show(&w, InvalidUtf8, Detail.{ offset = 12 })
    assert(err == ok)
    s := ""
    unsafe { s, err = view_bytes(b.b[..b.n]) }
    assert(err == ok && s == "byte 12: invalid UTF-8")
}

test "builder_len and builder_reset" (sys: *System) {
    b := builder(sys.alloc)
    err := append(&b, "abc")
    assert(err == ok && builder_len(&b) == 3)
    builder_reset(&b)
    assert(builder_len(&b) == 0)
    err = append(&b, "xy")
    s := finish(&b)
    assert(err == ok && s == "xy")
    free(sys.alloc, s)
}

test "builder_writer takes UTF-8 split across writes" (sys: *System) {
    b := builder(sys.alloc)
    w := builder_writer(&b)
    e: [3]u8 = .{ 0xE2, 0x82, 0xAC }       // U+20AC
    bad: [1]u8 = .{ 0x41 }                  // not a continuation byte
    f: [2]u8 = .{ 0xC3, 0xA9 }             // U+00E9
    r1 := io.write(&w, e[..1])
    r2 := io.write(&w, e[1..2])
    r3 := io.write(&w, bad[..])
    r4 := io.write(&w, e[2..])
    assert(r1 == ok && r2 == ok && r3 == InvalidUtf8 && r4 == ok && builder_len(&b) == 3)
    r1 = io.write(&w, f[..1])
    r2 = io.write_str(&w, "!")              // ends the cut sequence
    r3 = io.write(&w, f[1..])
    r4 = io.write(&w, f[..1])
    assert(r1 == ok && r2 == ok && r3 == InvalidUtf8 && r4 == ok)
    s := finish(&b)
    assert(s == "\u{20AC}\u{FFFD}!\u{FFFD}")
    free(sys.alloc, s)
    // io.copy with a 2-byte buffer
    text := [10]u8.{ 'h', 0xC3, 0xA9, 'l', 'l', 'o', ' ', 0xE2, 0x82, 0xAC }
    src := io.BytesReader.{ b = text[..] }
    r := io.bytes_reader(&src)
    b2 := builder(sys.alloc)
    w2 := builder_writer(&b2)
    buf: [2]u8
    n, err := io.copy(&w2, &r, buf[..])
    t := finish(&b2)
    assert(err == ok && n == 10 && t == "h\u{E9}llo \u{20AC}")
    free(sys.alloc, t)
}

// The pieces of an iterator, each in brackets (for the asserts above).
Pieces :: struct { b: [64]u8; n: int }
add_piece :: fn(p: *Pieces, s: string) {
    p.b[p.n] = '['
    p.n += 1
    for i in 0..len(s) {
        p.b[p.n] = s[i]
        p.n += 1
    }
    p.b[p.n] = ']'
    p.n += 1
}
is :: fn(p: *Pieces, s: string) -> bool {
    if p.n != len(s) { return false }
    for i in 0..len(s) {
        if p.b[i] != s[i] { return false }
    }
    return true
}
of_split :: fn(p: *Pieces, s: string, sep: string) {
    p.n = 0
    it := split(s, sep)
    while x := split_next(&it) { add_piece(p, x) }
}
of_fields :: fn(p: *Pieces, s: string) {
    p.n = 0
    it := fields(s)
    while x := fields_next(&it) { add_piece(p, x) }
}
of_lines :: fn(p: *Pieces, s: string) {
    p.n = 0
    it := lines(s)
    while x := lines_next(&it) { add_piece(p, x) }
}
