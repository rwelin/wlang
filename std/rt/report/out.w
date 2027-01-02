// std/rt/report: the text of every report a W program's runtime writes,
// the one implementation used by the interpreter (compiler/src/interp)
// and the runtime of the compiled targets (std/rt): trap reports (spec
// §17.2, the values of trap.format.values), the output of the test
// runner and its leak reports (§19), and the instrumentation trace and
// profile summary (§23).
// Internal: not part of the std API (spec §18).
//
// Everything is written to a Writer, whose errors are ignored; the
// arguments are plain data (numbers, names, locations as text), so the
// callers keep only the glue: where sites, names and clocks come from.
// The functions that the runtime's trap path uses have no boxed locals
// (spec mem.box.def): they work when the frame region is exhausted.
//
// out.w: values as text.
core :: import "std/core"
flt  :: import "std/rt/flt"

Writer :: core.Writer

// The tag of a function of the runtime (std/rt, std/rt/report) that
// returns an Error and is pub or used as a value: the capability member
// of std/core it implements, "Type.member" (spec err.trace.runtime). Its
// failing returns push one record, at the member's declaration; the
// runtime's other returns push nothing.
pub Implements :: struct { pub member: string }
pub implements :: fn(member: string) -> Implements { return Implements.{ member = member } }

DIGITS :: "0123456789abcdef"

pub put :: fn(w: *Writer, s: string) { _ = w.write_str(w.data, s) }

pub put_bytes :: fn(w: *Writer, b: []u8) { _ = w.write(w.data, b) }

// x in decimal.
pub put_uint :: fn(w: *Writer, x: u64) {
    p: u64 = 1
    while x / p >= 10 { p *= 10 }
    while p > 0 {
        d := cast(int, x / p % 10)
        put(w, DIGITS[d..d + 1])
        p /= 10
    }
}

// x in decimal, with '-' when negative.
pub put_int :: fn(w: *Writer, x: i64) {
    if x < 0 {
        put(w, "-")
        put_uint(w, 0 -% bitcast(u64, x))
        return
    }
    put_uint(w, bitcast(u64, x))
}

// The 64 bits x as a signed or an unsigned number.
pub put_num :: fn(w: *Writer, x: u64, signed: bool) {
    if signed { put_int(w, bitcast(i64, x)) } else { put_uint(w, x) }
}

// x by trap.format.float for a float of `bits` bits (32 or 64).
pub put_float :: fn(w: *Writer, x: f64, bits: int) {
    t: [48]u8
    n := flt.format(x, bits, t[..])
    put_bytes(w, t[..n])
}

pub put_bool :: fn(w: *Writer, b: bool) {
    if b { put(w, "true") } else { put(w, "false") }
}

// The UTF-8 encoding of code point c.
pub put_rune :: fn(w: *Writer, c: u32) {
    t: [4]u8
    n := 1
    if c < 0x80 {
        t[0] = truncate(u8, c)
    } else if c < 0x800 {
        t[0] = truncate(u8, 0xC0 | c >> 6)
        t[1] = truncate(u8, 0x80 | c & 0x3F)
        n = 2
    } else if c < 0x10000 {
        t[0] = truncate(u8, 0xE0 | c >> 12)
        t[1] = truncate(u8, 0x80 | c >> 6 & 0x3F)
        t[2] = truncate(u8, 0x80 | c & 0x3F)
        n = 3
    } else {
        t[0] = truncate(u8, 0xF0 | c >> 18)
        t[1] = truncate(u8, 0x80 | c >> 12 & 0x3F)
        t[2] = truncate(u8, 0x80 | c >> 6 & 0x3F)
        t[3] = truncate(u8, 0x80 | c & 0x3F)
        n = 4
    }
    put_bytes(w, t[..n])
}

// ---- tests --------------------------------------------------------------------------------

// A Writer into a fixed buffer, for the tests.
Fixed :: struct {
    b: [512]u8
    n: int
}

#tag implements("Writer.write")
fixed_write :: fn(data: any, b: []u8) -> Error {
    f := from_any(Fixed, data)
    for c in b {
        f.b[f.n] = c
        f.n += 1
    }
    return ok
}

#tag implements("Writer.write_str")
fixed_write_str :: fn(data: any, s: string) -> Error {
    f := from_any(Fixed, data)
    for i in 0..len(s) {
        f.b[f.n] = s[i]
        f.n += 1
    }
    return ok
}

fixed_writer :: fn(f: *Fixed) -> Writer {
    return Writer.{ data = to_any(f), write = fixed_write, write_str = fixed_write_str }
}

// Whether f holds exactly s; empties it.
holds :: fn(f: *Fixed, s: string) -> bool {
    n := f.n
    f.n = 0
    if n != len(s) { return false }
    for i in 0..n {
        if f.b[i] != s[i] { return false }
    }
    return true
}

expect :: fn(f: *Fixed, s: string) {
    same := holds(f, s)
    assert(same)
}

test "numbers, runes and floats" {
    f: Fixed
    w := fixed_writer(&f)
    put_uint(&w, 0)
    expect(&f, "0")
    max: u64 = 0xFFFF_FFFF_FFFF_FFFF
    put_uint(&w, max)
    expect(&f, "18446744073709551615")
    put_int(&w, -9223372036854775807 - 1)
    expect(&f, "-9223372036854775808")
    put_num(&w, max, true)
    put(&w, " ")
    put_num(&w, 10, false)
    expect(&f, "-1 10")
    put_rune(&w, 'a')
    put_rune(&w, 0xE9)
    put_rune(&w, 0x20AC)
    put_rune(&w, 0x1F600)
    expect(&f, "a\u{E9}\u{20AC}\u{1F600}")
    put_float(&w, 1.5, 64)
    put(&w, " ")
    x: f32 = 0.1
    put_float(&w, cast(f64, x), 32)
    put(&w, " ")
    put_bool(&w, false)
    expect(&f, "1.5 0.1 false")
}
