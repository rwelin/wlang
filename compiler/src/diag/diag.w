// diag: compile-time diagnostics (spec §0.4).
//
// A diagnostic is a code (the number of `Exxxx`, Appendix C), a primary
// location (a file and a byte offset) and a human-readable message (not
// normative).  The checker phases add diagnostics in any order; `write`
// sorts them by (display path, line, column, code) and drops duplicates,
// as `--diag-format=codes` requires (diag.format.order), and uses the same
// order for the human format.
io  :: import "std/io"
str :: import "std/str"
vec :: import "vec"
source :: import "source"

pub Diag :: struct {
    pub file: int       // index into the source table given to `write`
    pub off:  int       // byte offset of the primary location
    pub code: int       // 201 for E0201
    pub msg:  string    // message text; owned by whoever made it
}

pub Diags :: struct {
    pub list: vec.Vec(Diag)
}

pub Format :: enum { human; codes }

pub add :: fn(d: *Diags, a: *Allocator, file: int, off: int, code: int, msg: string) {
    vec.push(&d.list, a, Diag.{ file = file, off = off, code = code, msg = msg })
}

pub count :: fn(d: *Diags) -> int { return d.list.n }

pub release :: fn(d: *Diags, a: *Allocator) { vec.free(&d.list, a) }

// A located diagnostic, ready for sorting.
Line :: struct {
    path: string
    line: int
    col:  int
    code: int
    file: int
    msg:  string
}

less :: fn(x: *Line, y: *Line) -> bool {
    c := str.compare(x.path, y.path)
    if c != 0 { return c < 0 }
    if x.line != y.line { return x.line < y.line }
    if x.col != y.col { return x.col < y.col }
    return x.code < y.code
}

same_place :: fn(x: *Line, y: *Line) -> bool {
    return x.path == y.path && x.line == y.line && x.col == y.col && x.code == y.code
}

// Stable merge sort of xs, using tmp (same length) as scratch.
sort_lines :: fn(xs: []Line, tmp: []Line) {
    n := len(xs)
    if n < 2 { return }
    width := 1
    while width < n {
        i := 0
        while i < n {
            mid := min(i + width, n)
            hi := min(i + 2 * width, n)
            a := i
            b := mid
            k := i
            while a < mid && b < hi {
                if less(&xs[b], &xs[a]) {
                    tmp[k] = xs[b]
                    b += 1
                } else {
                    tmp[k] = xs[a]
                    a += 1
                }
                k += 1
            }
            while a < mid {
                tmp[k] = xs[a]
                a += 1
                k += 1
            }
            while b < hi {
                tmp[k] = xs[b]
                b += 1
                k += 1
            }
            i = hi
        }
        for j in 0..n { xs[j] = tmp[j] }
        width *= 2
    }
}

// "E0201" for 201.
pub code_name :: fn(code: int, out: *[5]u8) -> []u8 {
    // codes from 10000 are the temporary X codes of milestone 6b (check.unimplemented)
    out[0] = 'E'
    v := code
    if code >= 10000 {
        out[0] = 'X'
        v = code - 10000
    }
    for k in 0..4 {
        out[4 - k] = truncate(u8, cast(int, '0') + v % 10)
        v /= 10
    }
    return out[..]
}

write_int :: fn(w: *io.Writer, x: int) -> Error {
    tmp: [20]u8
    i := 20
    v := x
    if v < 0 { v = -v }
    while true {
        i -= 1
        tmp[i] = truncate(u8, cast(int, '0') + v % 10)
        v /= 10
        if v == 0 { break }
    }
    if x < 0 {
        i -= 1
        tmp[i] = '-'
    }
    return io.write(w, tmp[i..])
}

// Writes every diagnostic to w in the given format (sorted, without
// duplicates).  `srcs[d.file]` is the source of each diagnostic.
pub write :: fn(d: *Diags, srcs: []source.Source, a: *Allocator, w: *io.Writer, f: Format) -> Error {
    n := d.list.n
    if n == 0 { return ok }
    lines := vec.make(Line, a, n)
    defer vec.free_slice(a, lines)
    tmp := vec.make(Line, a, n)
    defer vec.free_slice(a, tmp)
    for i in 0..n {
        g := d.list.items[i]
        s := &srcs[g.file]
        l, c := source.line_col(s, a, g.off)
        lines[i] = Line.{ path = s.display, line = l, col = c, code = g.code, file = g.file, msg = g.msg }
    }
    sort_lines(lines, tmp)
    for i in 0..n {
        if i > 0 && same_place(&lines[i - 1], &lines[i]) { continue }
        err := write_one(&lines[i], srcs, a, w, f)
        if err != ok { return err }
    }
    return ok
}

write_one :: fn(l: *Line, srcs: []source.Source, a: *Allocator, w: *io.Writer, f: Format) -> Error {
    cn: [5]u8
    err := io.write_str(w, l.path)
    if err == ok { err = io.write_str(w, ":") }
    if err == ok { err = write_int(w, l.line) }
    if err == ok { err = io.write_str(w, ":") }
    if err == ok { err = write_int(w, l.col) }
    if f == .codes {
        if err == ok { err = io.write_str(w, ": ") }
        if err == ok { err = io.write(w, code_name(l.code, &cn)) }
        if err == ok { err = io.write_str(w, "\n") }
        return err
    }
    if err == ok { err = io.write_str(w, ": error[") }
    if err == ok { err = io.write(w, code_name(l.code, &cn)) }
    if err == ok { err = io.write_str(w, "]: ") }
    if err == ok { err = io.write_str(w, l.msg) }
    if err == ok { err = io.write_str(w, "\n") }
    if err != ok { return err }
    // the source line and a caret under the column
    text := source.line_text(&srcs[l.file], a, l.line)
    if len(text) == 0 && l.col > 1 { return ok }
    err = io.write_str(w, "    ")
    if err == ok { err = write_printable(w, text) }
    if err == ok { err = io.write_str(w, "\n    ") }
    for i in 0..l.col - 1 {
        if err != ok { break }
        if i < len(text) && text[i] == '\t' {
            err = io.write_str(w, "\t")
        } else if i < len(text) && text[i] >= 0x80 && text[i] < 0xC0 {
            // a UTF-8 continuation byte takes no column on a terminal
        } else {
            err = io.write_str(w, " ")
        }
    }
    if err == ok { err = io.write_str(w, "^\n") }
    return err
}

// Writes the bytes of a source line, replacing bytes that a terminal
// would misinterpret (control characters, invalid UTF-8) by '?'.
write_printable :: fn(w: *io.Writer, text: []u8) -> Error {
    ok_text := true
    for c in text {
        if (c < 0x20 && c != '\t') || c == 0x7F || c >= 0x80 { ok_text = false }
    }
    if ok_text { return io.write(w, text) }
    q := [1]u8.{ '?' }
    for i in 0..len(text) {
        c := text[i]
        err := ok
        if (c < 0x20 && c != '\t') || c == 0x7F || c >= 0x80 {
            err = io.write(w, q[..])
        } else {
            err = io.write(w, text[i..i + 1])
        }
        if err != ok { return err }
    }
    return ok
}

test "codes format: sorted, deduplicated" (sys: *System) {
    ta := [6]u8.{ 'x', '\n', 'y', 'z', '\n', 'w' }
    tb := [2]u8.{ 'q', '\n' }
    srcs: [2]source.Source
    srcs[0] = source.make("b.w", "b.w", ta[..])
    srcs[1] = source.make("a.w", "a.w", tb[..])
    d: Diags
    add(&d, sys.alloc, 0, 3, 450, "m1")
    add(&d, sys.alloc, 0, 3, 301, "m2")
    add(&d, sys.alloc, 1, 0, 201, "m3")
    add(&d, sys.alloc, 0, 3, 450, "m1 again")
    add(&d, sys.alloc, 0, 0, 999, "m4")
    assert(count(&d) == 5)
    // the formatted output is checked by the driver's conformance tests;
    // here: sorting puts a.w first and keeps the order of codes
    lines := vec.make(Line, sys.alloc, 5)
    tmp := vec.make(Line, sys.alloc, 5)
    for i in 0..5 {
        g := d.list.items[i]
        l, c := source.line_col(&srcs[g.file], sys.alloc, g.off)
        lines[i] = Line.{ path = srcs[g.file].display, line = l, col = c, code = g.code, file = g.file, msg = g.msg }
    }
    sort_lines(lines, tmp)
    assert(lines[0].path == "a.w" && lines[1].code == 999 && lines[2].code == 301)
    assert(lines[3].code == 450 && lines[4].code == 450 && lines[2].line == 2 && lines[2].col == 2)
    vec.free_slice(sys.alloc, lines)
    vec.free_slice(sys.alloc, tmp)
    release(&d, sys.alloc)
    source.release(&srcs[0], sys.alloc)
    source.release(&srcs[1], sys.alloc)
}

test "code names" {
    cn: [5]u8
    b := code_name(201, &cn)
    assert(b[0] == 'E' && b[1] == '0' && b[2] == '2' && b[3] == '0' && b[4] == '1')
}
