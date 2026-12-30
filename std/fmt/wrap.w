// wrap.w: the formatting wrappers (spec std.fmt.wrappers) and `sprint`.

// An integer to write in hexadecimal (`hex`, `hex_width`).
pub Hex :: struct {
    mag:    u64     // the magnitude
    neg:    bool
    digits: int     // the least number of digits (zeros in front)
}

// Returns x as a wrapper that `print` writes in lowercase hexadecimal,
// without a prefix and with "-" before a negative value: "ff", "-1a".
//
// x may have any integer type. Cost: instantiates one small function per
// type. Pure.
pub hex :: fn(x: $T) -> Hex { return hex_width(x, 1) }

// Returns x as a wrapper that `print` writes as `hex` does, with zeros in
// front to at least digits digits: hex_width(10, 4) prints "000a".
//
// x may have any integer type. Cost: instantiates one small function per
// type. Pure.
pub hex_width :: fn(x: $T, digits: int) -> Hex
    requires digits >= 1 && digits <= 16
{
    // a switch rather than `x < 0`, which C compilers flag as always
    // false for unsigned T
    v := x
    switch to_any(&v) {
    case i64(s): return hex_signed(s, digits)
    case i32(s): return hex_signed(cast(i64, s), digits)
    case i16(s): return hex_signed(cast(i64, s), digits)
    case i8(s):  return hex_signed(cast(i64, s), digits)
    case u64(u): return Hex.{ mag = u, digits = digits }
    case u32(u): return Hex.{ mag = cast(u64, u), digits = digits }
    case u16(u): return Hex.{ mag = cast(u64, u), digits = digits }
    case u8(u):  return Hex.{ mag = cast(u64, u), digits = digits }
    else:        assert(false, "fmt.hex of a % (not an integer)", type_name(T))
    }
    return Hex.{}
}

hex_signed :: fn(x: i64, digits: int) -> Hex {
    if x < 0 {
        // 0 - (x + 1) cannot overflow, even for the most negative value
        return Hex.{ mag = cast(u64, 0 - (x + 1)) + 1, neg = true, digits = digits }
    }
    return Hex.{ mag = cast(u64, x), digits = digits }
}

// Bytes to write as two lowercase hexadecimal digits each (`hex_bytes`).
pub HexBytes :: struct {
    b: []u8         // a view
}

// Returns a wrapper that `print` writes as the bytes of b, two lowercase
// hexadecimal digits each and nothing between them: "00ff10".
//
// The wrapper is a view into b. Pure.
pub hex_bytes :: fn(b: []u8) -> HexBytes { return HexBytes.{ b = b } }

// A value to write in a field of a width (`pad`).
pub Pad :: struct {
    v:     any
    width: int
}

// Returns a wrapper that `print` writes as it writes v, with spaces to a
// width of at least |width| code points: in front of it (aligned right)
// if width > 0, after it (aligned left) if width < 0.
//
// v is the one value after width; it may be another wrapper:
// pad(8, hex(x)). The wrapper refers to the caller's copy of v (spec
// fn.variadic.any), so it is used in the statement that makes it.
pub pad :: fn(width: int, v: ..any) -> Pad
    requires len(v) == 1
{
    return Pad.{ v = v[0], width = width }
}

// A float to write with a fixed number of digits after the point (`fixed`).
pub Fixed :: struct {
    x:      f64
    digits: int
}

// Returns a wrapper that `print` writes as x in decimal, rounded to
// digits digits after the point: fixed(2.675, 2) prints "2.67" (x is
// slightly below 2.675), fixed(-1.5, 0) "-2".
//
// The rounding is exact, to the nearest and ties to even, and the point
// is left out when digits is 0. A negative x, and -0.0, keep their "-"
// even when they round to zero ("-0.00"); NaN and the infinities print as
// `write_float` prints them. Pure.
pub fixed :: fn(x: f64, digits: int) -> Fixed
    requires digits >= 0 && digits <= 40
{
    return Fixed.{ x = x, digits = digits }
}

// A string to write as a W string literal (`quoted`).
pub Quoted :: struct {
    s: string       // a view
}

// Returns a wrapper that `print` writes as a W string literal that
// denotes s: in double quotes, with the escapes \n \r \t \0 \\ \" and
// \xHH for the other ASCII control characters; other characters are
// written as they are.
//
// The wrapper is a view of s. Pure.
pub quoted :: fn(s: string) -> Quoted { return Quoted.{ s = s } }

// A value with its own writing function (`custom`).
pub Custom :: struct {
    v:     any
    write: fn(w: *Writer, v: any) -> Error
}

// Returns a wrapper that `print` writes by calling write(w, v): how a type
// of a program is printed.
//
// v is usually `to_any(&x)`; it must stay valid while the wrapper is used.
pub custom :: fn(v: any, write: fn(w: *Writer, v: any) -> Error) -> Custom {
    return Custom.{ v = v, write = write }
}

// Returns format with its placeholders replaced, as `print` writes it, in
// a new allocation from a.
//
// Free the result with `str.free`. Errors: `OutOfMemory`.
pub sprint :: fn(a: *Allocator, format: string, args: ..any) -> (string, Error)
    requires placeholders(format) == len(args)
{
    b := str.builder(a)
    err := append(&b, format, ..args)
    if err != ok {
        str.builder_release(&b)
        return _, err
    }
    return str.finish(&b), ok
}

DIGITS :: "0123456789abcdef"

write_hex :: fn(w: *Writer, h: Hex) -> Error {
    buf: [17]u8
    i := 17
    v := h.mag
    while v != 0 || 17 - i < h.digits {
        i -= 1
        buf[i] = DIGITS[cast(int, v & 15)]
        v >>= 4
    }
    if h.neg {
        i -= 1
        buf[i] = '-'
    }
    return io.write(w, buf[i..])
}

write_hex_bytes :: fn(w: *Writer, h: HexBytes) -> Error {
    buf: [64]u8
    n := 0
    for c in h.b {
        buf[n] = DIGITS[cast(int, c >> 4)]
        buf[n + 1] = DIGITS[cast(int, c & 15)]
        n += 2
        if n == len(buf) {
            err := io.write(w, buf[..])
            if err != ok { return err }
            n = 0
        }
    }
    return io.write(w, buf[..n])
}

// The Writer that counts the code points written to it: data is an *int.
count_write :: fn(data: any, bytes: []u8) -> Error {
    for c in bytes {
        if c & 0xC0 != 0x80 { from_any(int, data).* += 1 }
    }
    return ok
}

count_write_str :: fn(data: any, s: string) -> Error {
    from_any(int, data).* += str.rune_count(s)
    return ok
}

write_spaces :: fn(w: *Writer, n: int) -> Error {
    k := n
    while k > 0 {
        m := min(k, 16)
        err := io.write_str(w, "                "[..m])
        if err != ok { return err }
        k -= m
    }
    return ok
}

write_pad :: fn(w: *Writer, p: Pad) -> Error {
    n := 0
    cw := Writer.{ data = to_any(&n), write = count_write, write_str = count_write_str }
    err := write_any(&cw, p.v)
    if err != ok { return err }
    width := abs(p.width)
    if p.width > 0 { err = write_spaces(w, width - n) }
    if err == ok { err = write_any(w, p.v) }
    if err == ok && p.width < 0 { err = write_spaces(w, width - n) }
    return err
}

// The escape of the byte c in a string literal, "x" for \xHH, or "".
escape :: fn(c: u8) -> string {
    if c == '\n' { return "\\n" }
    if c == '\r' { return "\\r" }
    if c == '\t' { return "\\t" }
    if c == 0 { return "\\0" }
    if c == '\\' { return "\\\\" }
    if c == '"' { return "\\\"" }
    if c < 0x20 || c == 0x7F { return "x" }
    return ""
}

write_quoted :: fn(w: *Writer, q: Quoted) -> Error {
    err := io.write_str(w, "\"")
    start := 0
    s := q.s
    for i in 0..len(s) {
        if err != ok { return err }
        c := s[i]
        esc := escape(c)
        if len(esc) == 0 { continue }
        err = io.write_str(w, s[start..i])
        if err == ok {
            if esc == "x" {
                hx := [4]u8.{ '\\', 'x', DIGITS[cast(int, c >> 4)], DIGITS[cast(int, c & 15)] }
                err = io.write(w, hx[..])
            } else {
                err = io.write_str(w, esc)
            }
        }
        start = i + 1
    }
    if err == ok { err = io.write_str(w, s[start..]) }
    if err == ok { err = io.write_str(w, "\"") }
    return err
}
