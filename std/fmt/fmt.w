// std/fmt (spec §18.4). print and write_any are the code of spec §22.9
// (write_any also accepts the other integer widths and f32).
io  :: import "std/io"
str :: import "std/str"
raw :: import "std/raw"

pub Writer :: io.Writer

pub placeholders :: fn(format: string) -> int {
    n := 0
    i := 0
    while i < len(format) {
        if format[i] == '%' {
            if i + 1 < len(format) && format[i + 1] == '%' {
                i += 2
                continue
            }
            n += 1
        }
        i += 1
    }
    return n
}

pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    next := 0
    start := 0
    i := 0
    while i < len(format) {
        if format[i] != '%' {
            i += 1
            continue
        }
        err := io.write_str(w, format[start..i])     // '%' is ASCII: always a boundary
        if err != ok { return err }
        if i + 1 < len(format) && format[i + 1] == '%' {
            start = i + 1                            // the second '%' is printed literally
            i += 2
            continue
        }
        err = write_any(w, args[next])
        if err != ok { return err }
        next += 1
        i += 1
        start = i
    }
    return io.write_str(w, format[start..])
}

pub write_any :: fn(w: *Writer, a: any) -> Error {
    switch a {
    case i64(v):
        return write_int(w, v)
    case u64(v):
        return write_uint(w, v)
    case f64(v):
        return write_float(w, v)
    case string(v):
        return io.write_str(w, v)
    case rune(r):
        return write_rune(w, r)
    case bool(v):
        if v { return io.write_str(w, "true") }
        return io.write_str(w, "false")
    case Error(e):
        return io.write_str(w, error_name(e))
    case i32(v):
        return write_int(w, cast(i64, v))
    case i16(v):
        return write_int(w, cast(i64, v))
    case i8(v):
        return write_int(w, cast(i64, v))
    case u32(v):
        return write_uint(w, cast(u64, v))
    case u16(v):
        return write_uint(w, cast(u64, v))
    case u8(v):
        return write_uint(w, cast(u64, v))
    case f32(v):
        return write_float(w, cast(f64, v))
    else:
        return print(w, "<%>", any_type_name(a))
    }
}

// The Writer behind append: data is the *str.Builder.
builder_write :: fn(data: any, bytes: []u8) -> Error {
    s := ""
    err := ok
    unsafe { s, err = str.view_bytes(bytes) }
    if err != ok { return err }
    return str.append(from_any(str.Builder, data), s)
}

builder_write_str :: fn(data: any, s: string) -> Error {
    return str.append(from_any(str.Builder, data), s)
}

pub append :: fn(b: *str.Builder, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    w := Writer.{ data = to_any(b), write = builder_write, write_str = builder_write_str }
    return print(&w, format, ..args)
}

write_digits :: fn(w: *Writer, buf: *[20]u8, from: int) -> Error {
    s := ""
    err := ok
    unsafe { s, err = str.view_bytes(buf[from..]) }
    if err != ok { return err }
    return io.write_str(w, s)
}

pub write_int :: fn(w: *Writer, x: i64) -> Error {
    buf: [20]u8
    // negative accumulation: MIN has no positive counterpart
    v := x
    if v > 0 { v = -v }
    i := 20
    while true {
        i -= 1
        buf[i] = truncate(u8, cast(i64, '0') - v % 10)
        v /= 10
        if v == 0 { break }
    }
    if x < 0 {
        i -= 1
        buf[i] = '-'
    }
    return write_digits(w, &buf, i)
}

pub write_uint :: fn(w: *Writer, x: u64) -> Error {
    buf: [20]u8
    v := x
    i := 20
    while true {
        i -= 1
        buf[i] = truncate(u8, cast(u64, '0') + v % 10)
        v /= 10
        if v == 0 { break }
    }
    return write_digits(w, &buf, i)
}

// Shortest decimal form that reads back as x (compiler intrinsic):
// "1.5", "100.0", "1.0e+20", "nan", "inf", "-inf".
fmt_f64 :: fn(buf: []u8, x: f64) -> int { panic("fmt_f64 is a compiler intrinsic") }

pub write_float :: fn(w: *Writer, x: f64) -> Error {
    buf: [32]u8
    n := fmt_f64(buf[..], x)
    s := ""
    err := ok
    unsafe { s, err = str.view_bytes(buf[..n]) }
    if err != ok { return err }
    return io.write_str(w, s)
}

pub write_rune :: fn(w: *Writer, r: rune) -> Error {
    buf: [4]u8
    c := cast(u32, r)
    n := 1
    if c < 0x80 {
        buf[0] = truncate(u8, c)
    } else if c < 0x800 {
        buf[0] = truncate(u8, 0xC0 | (c >> 6))
        buf[1] = truncate(u8, 0x80 | (c & 0x3F))
        n = 2
    } else if c < 0x10000 {
        buf[0] = truncate(u8, 0xE0 | (c >> 12))
        buf[1] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
        buf[2] = truncate(u8, 0x80 | (c & 0x3F))
        n = 3
    } else {
        buf[0] = truncate(u8, 0xF0 | (c >> 18))
        buf[1] = truncate(u8, 0x80 | ((c >> 12) & 0x3F))
        buf[2] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
        buf[3] = truncate(u8, 0x80 | (c & 0x3F))
        n = 4
    }
    return io.write(w, buf[..n])
}
