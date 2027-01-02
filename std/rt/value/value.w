// std/rt/value: values as text, the one rule of the language for writing
// a value (spec trap.format.values): `fmt.write_any` and, on the compiled
// targets, the messages of `assert`, `audit` and `panic` (through the
// runtime std/rt; the interpreter writes those with the same functions
// over its own memory, compiler/src/interp/trap.w). Internal: not part of
// the std API (spec §18), and its internal declarations belong to the
// implementation (std.src.internal).
//
// The numbers, floats, runes and quoted strings are written here once;
// `fmt.write_int` and its siblings forward to them. An aggregate or enum
// is written from a table that describes its type: the compiler builds
// it (compiler/src/ir/values.w) for the types whose values can reach an
// `any` in the program, and only when the program can write one, so a
// program that never does carries neither the table nor `write`
// (`formatter` is then `none`).
core :: import "std/core"
raw  :: import "std/raw"
flt  :: import "std/rt/flt"

Writer :: core.Writer

// ---- the table (supplied by the compiler) ---------------------------------------------------

// The table's words: words[0] is the number of type ids N, words[1 + id]
// the node of type id id (0: not described, written "<" type name ">"),
// then the nodes. A node starts with a word kind | x << 8 (K_*, x as
// noted) and continues with the words noted.
#tag raw.supplied
words :: fn() -> []u32 { return []u32.{} }

// The names of the table (members, fields, variants, types), one after
// the other: a node names one by its offset and length.
#tag raw.supplied
names :: fn() -> string { return "" }

// `write` when the program can write a described value, else none.
#tag raw.supplied
pub formatter :: fn() -> ?fn(w: *Writer, a: any) -> Error { return write }

// The block a refers to, checked like a load through it (stale: a trap).
#tag raw.supplied
block :: unsafe fn(a: any) -> raw.Block { return block(a) }

// ---- the error trace (supplied by the compiler) ---------------------------------------------

// The address of the calling thread's trace block (spec §10.4; 0: none),
// which std/errors reads: ring[32] of {sk, code: u32} with sk = site << 9
// | back << 3 | ends << 2 | kind, then n, held, lo and depth (u32), 272
// bytes (compiler/src/interp/trace.w, std/rt/etrace.w).
#tag raw.supplied
pub trace_block :: fn() -> uint { return 0 }

// A text of the site of a trace record: which 0 its location
// FILE:LINE:COL, 1 the display name of its function, or of the capability
// member for a record of the runtime.
#tag raw.supplied
pub trace_site :: fn(site: u32, which: int) -> string { return "" }

K_INT    : u32 : 1     // x: size | signed << 4
K_FLOAT  : u32 : 2     // x: size
K_BOOL   : u32 : 3
K_RUNE   : u32 : 4
K_STRING : u32 : 5     // also bytes
K_ERROR  : u32 : 6
K_ENUM   : u32 : 7     // x as K_INT; n, then n × (value low, value high, name offset, name length)
K_OPT    : u32 : 8     // x: the niche (0 a flag, 1 a null address, 2 a length of all ones); payload node, flag offset
K_ARRAY  : u32 : 9     // length, element node, element size
K_SLICE  : u32 : 10    // element node, element size
K_STRUCT : u32 : 11    // n, then n × (name offset, name length, field offset, node)
K_UNION  : u32 : 12    // x: tag size; n, payload offset, then n × (name offset, name length, node or 0)
K_NAMED  : u32 : 13    // name offset, name length: written "<" name ">"

// Values nested deeper than this are written "...": a slice can refer
// to the memory that holds it.
pub MAX_DEPTH :: 32

// Writes the value a refers to by trap.format.values, as an argument is
// written.
//
// Errors: the writer's.
pub write :: fn(w: *Writer, a: any) -> Error {
    unsafe {
        t := walk(w)
        id := cast(uint, any_id(a))
        k: uint = 0
        if id < word(t, 0) { k = word(t, id +% 1) }
        if k == 0 {
            put(w, "<") else return
            put(w, any_type_name(a)) else return
            return put(w, ">")
        }
        return write_at(t, block(a).addr, k, false, 0)
    }
}

// Writes the value at p described by node k, as an argument is written.
// The runtime writes the aggregates of trap messages with it.
//
// Errors: the writer's.
pub write_node :: unsafe fn(w: *Writer, p: rawptr, k: u32) -> Error {
    t := walk(w)
    return write_at(t, p, cast(uint, k), false, 0)
}

// A walk over a value: the writer, the table's words and names. The
// table is the compiler's, so it is read without checks.
Walk :: struct {
    w:  *Writer
    tw: uint
    nb: raw.Block
}

walk :: unsafe fn(w: *Writer) -> Walk {
    return Walk.{ w = w, tw = cast(uint, raw.slice_block(words()).addr), nb = raw.string_block(names()) }
}

// Word i of the table.
word :: unsafe fn(t: Walk, i: uint) -> uint { return cast(uint, raw.load(u32, cast(rawptr, t.tw +% 4 *% i))) }

// The name at words i, i + 1 (offset, length).
name :: unsafe fn(t: Walk, i: uint) -> string {
    b := t.nb
    b.addr = raw.offset(b.addr, cast(int, word(t, i)))
    return raw.make_string(b, cast(int, word(t, i +% 1)))
}

// The value at p, described by node k; nested: a part of an aggregate.
write_at :: unsafe fn(t: Walk, p: rawptr, k: uint, nested: bool, depth: int) -> Error {
    w := t.w
    kd := cast(u32, word(t, k) & 0xFF)
    x := cast(u32, word(t, k) >> 8)
    if depth > MAX_DEPTH && kd >= K_OPT && kd <= K_UNION { return put(w, "...") }
    switch kd {
    case K_INT:
        if x >> 4 != 0 { return write_int(w, load_int(p, x)) }
        return write_uint(w, bitcast(u64, load_int(p, x)))
    case K_FLOAT:
        if x == 4 { return write_float(w, cast(f64, raw.load(f32, p)), 32) }
        return write_float(w, raw.load(f64, p), 64)
    case K_BOOL:
        if raw.load(bool, p) { return put(w, "true") }
        return put(w, "false")
    case K_RUNE:
        r := raw.load(rune, p)
        if nested { return write_rune_quoted(w, r) }
        return write_rune(w, r)
    case K_STRING:
        s := raw.load(string, p)
        if nested { return write_quoted(w, s, '"') }
        return put(w, s)
    case K_ERROR:
        return put(w, error_name(raw.load(Error, p)))
    case K_ENUM:
        v := bitcast(u64, load_int(p, x))
        e := k +% 2
        for i in 0..word(t, k +% 1) {
            if cast(u64, word(t, e)) | cast(u64, word(t, e +% 1)) << 32 == v {
                if nested { put(w, ".") else return }
                return put(w, name(t, e +% 2))
            }
            e +%= 4
        }
        if x >> 4 != 0 { return write_int(w, bitcast(i64, v)) }
        return write_uint(w, v)
    case K_OPT:
        there := false
        if x == 0 {
            there = raw.load(bool, cast(rawptr, cast(uint, p) +% word(t, k +% 2)))
        } else if x == 1 {
            there = raw.load(u64, p) != 0
        } else {
            there = raw.load(u64, raw.offset(p, 16)) != 0xFFFF_FFFF_FFFF_FFFF
        }
        if !there { return put(w, "none") }
        return write_at(t, p, word(t, k +% 1), nested, depth + 1)
    case K_ARRAY:
        return write_elems(t, p, word(t, k +% 1), k +% 2, depth)
    case K_SLICE:
        s := raw.load([]u8, p)
        if len(s) == 0 { return put(w, "[]") }
        return write_elems(t, raw.slice_block(s).addr, cast(uint, len(s)), k +% 1, depth)
    case K_STRUCT:
        put(w, ".{") else return
        f := k +% 2
        for i in 0..word(t, k +% 1) {
            if i > 0 { put(w, ", ") else return }
            put(w, name(t, f)) else return
            put(w, " = ") else return
            write_at(t, cast(rawptr, cast(uint, p) +% word(t, f +% 2)), word(t, f +% 3), true, depth + 1) else return
            f +%= 4
        }
        return put(w, "}")
    case K_UNION:
        tag := cast(uint, raw.load(u8, p))
        if x == 2 { tag = cast(uint, raw.load(u16, p)) }
        v := k +% 3 +% 3 *% tag
        put(w, ".") else return
        put(w, name(t, v)) else return
        e := word(t, v +% 2)
        if e == 0 { return ok }
        put(w, "(") else return
        write_at(t, cast(rawptr, cast(uint, p) +% word(t, k +% 2)), e, true, depth + 1) else return
        return put(w, ")")
    else:
        put(w, "<") else return
        put(w, name(t, k +% 1)) else return
        return put(w, ">")
    }
}

// "[" the n elements at p "]"; words at k: the element node and size.
write_elems :: unsafe fn(t: Walk, p: rawptr, n: uint, k: uint, depth: int) -> Error {
    w := t.w
    e := word(t, k)
    size := word(t, k +% 1)
    q := cast(uint, p)
    put(w, "[") else return
    for i in 0..n {
        if i > 0 { put(w, ", ") else return }
        write_at(t, cast(rawptr, q), e, true, depth + 1) else return
        q +%= size
    }
    return put(w, "]")
}

// The integer at p of size x & 15, sign-extended if x >> 4 is 1.
load_int :: unsafe fn(p: rawptr, x: u32) -> i64 {
    signed := x >> 4 != 0
    switch x & 15 {
    case 1:
        if signed { return cast(i64, raw.load(i8, p)) }
        return cast(i64, raw.load(u8, p))
    case 2:
        if signed { return cast(i64, raw.load(i16, p)) }
        return cast(i64, raw.load(u16, p))
    case 4:
        if signed { return cast(i64, raw.load(i32, p)) }
        return cast(i64, raw.load(u32, p))
    else:
        return raw.load(i64, p)
    }
}

// ---- numbers, runes and quoted text ---------------------------------------------------------

put :: fn(w: *Writer, s: string) -> Error { return w.write_str(w.data, s) }

write_digits :: fn(w: *Writer, buf: *[20]u8, from: int) -> Error { return w.write(w.data, buf[from..]) }

// Writes x in decimal.
//
// Errors: the writer's.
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

// Writes x in decimal.
//
// Errors: the writer's.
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

// Writes x by trap.format.float for a float of `bits` bits (32 or 64).
//
// Errors: the writer's.
pub write_float :: fn(w: *Writer, x: f64, bits: int) -> Error {
    buf: [32]u8
    n := flt.format(x, bits, buf[..])
    return w.write(w.data, buf[..n])
}

// Writes the UTF-8 encoding of r.
//
// Errors: the writer's.
pub write_rune :: fn(w: *Writer, r: rune) -> Error {
    buf: [4]u8
    n := encode(r, &buf)
    return w.write(w.data, buf[..n])
}

// Writes r as a W rune literal: in single quotes, escaped as
// `write_quoted` escapes.
//
// Errors: the writer's.
pub write_rune_quoted :: fn(w: *Writer, r: rune) -> Error {
    put(w, "'") else return
    c := cast(u32, r)
    esc := ""
    if c < 0x80 { esc = escape(truncate(u8, c), '\'') }
    if len(esc) > 0 {
        write_escape(w, truncate(u8, c), esc) else return
    } else {
        write_rune(w, r) else return
    }
    return put(w, "'")
}

// The UTF-8 encoding of r in buf; its length.
encode :: fn(r: rune, buf: *[4]u8) -> int {
    c := cast(u32, r)
    if c < 0x80 {
        buf[0] = truncate(u8, c)
        return 1
    }
    if c < 0x800 {
        buf[0] = truncate(u8, 0xC0 | (c >> 6))
        buf[1] = truncate(u8, 0x80 | (c & 0x3F))
        return 2
    }
    if c < 0x10000 {
        buf[0] = truncate(u8, 0xE0 | (c >> 12))
        buf[1] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
        buf[2] = truncate(u8, 0x80 | (c & 0x3F))
        return 3
    }
    buf[0] = truncate(u8, 0xF0 | (c >> 18))
    buf[1] = truncate(u8, 0x80 | ((c >> 12) & 0x3F))
    buf[2] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
    buf[3] = truncate(u8, 0x80 | (c & 0x3F))
    return 4
}

// Writes s as a W string literal (q '"') or the inside of a rune
// literal (q '\''): in quotes q, with the escapes \n \r \t \0 \\ \q and
// \xHH for the other ASCII control characters; other characters are
// written as they are.
//
// Errors: the writer's.
pub write_quoted :: fn(w: *Writer, s: string, q: u8) -> Error {
    qs := "\""
    if q == '\'' { qs = "'" }
    put(w, qs) else return
    write_quoted_text(w, s, q) else return
    return put(w, qs)
}

DIGITS :: "0123456789abcdef"

write_quoted_text :: fn(w: *Writer, s: string, q: u8) -> Error {
    start := 0
    for i in 0..len(s) {
        c := s[i]
        esc := escape(c, q)
        if len(esc) == 0 { continue }
        put(w, s[start..i]) else return
        write_escape(w, c, esc) else return
        start = i + 1
    }
    return put(w, s[start..])
}

// Writes the escape esc of byte c (escape).
write_escape :: fn(w: *Writer, c: u8, esc: string) -> Error {
    if esc != "x" { return put(w, esc) }
    hx := [4]u8.{ '\\', 'x', DIGITS[cast(int, c >> 4)], DIGITS[cast(int, c & 15)] }
    return w.write(w.data, hx[..])
}

// The escape of the byte c in a literal quoted by q, "x" for \xHH, or "".
escape :: fn(c: u8, q: u8) -> string {
    if c == '\n' { return "\\n" }
    if c == '\r' { return "\\r" }
    if c == '\t' { return "\\t" }
    if c == 0 { return "\\0" }
    if c == '\\' { return "\\\\" }
    if c == q && q == '"' { return "\\\"" }
    if c == q { return "\\'" }
    if c < 0x20 || c == 0x7F { return "x" }
    return ""
}
