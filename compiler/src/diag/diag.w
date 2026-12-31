// diag: compile-time diagnostics (spec §0.4).
//
// A diagnostic is a code (the number of `Exxxx`, Appendix C), a primary
// location (a file and a byte offset) and a human-readable message (not
// normative).  A lint diagnostic (spec §24.8) has a lint name instead of
// a code, a location given as a display path, line and column, and may be
// a warning.  The checker phases add diagnostics in any order; `write`
// sorts them by (display path, line, column, code or name) and drops
// duplicates, as `--diag-format=codes` requires (diag.format.order,
// diag.lint.format), and uses the same order for the human format.
io  :: import "std/io"
str :: import "std/str"
vec :: import "vec"
source :: import "source"

pub Diag :: struct {
    pub file: int       // index into the source table given to `write` (lint: -1 if none)
    pub off:  int       // byte offset of the primary location
    pub code: int       // 201 for E0201 (lint: 0)
    pub msg:  string    // message text; owned by whoever made it
    // a lint diagnostic: its name, location and severity
    pub name: string
    pub path: string
    pub line: int
    pub col:  int
    pub warn: bool
    // informative lines written after it in the human format, each
    // "  text\n" (spliced code: where it came from; "": none)
    pub notes: string
}

pub Diags :: struct {
    pub list:  vec.Vec(Diag)
    pub warns: int      // the number of warnings among them
}

pub Format :: enum { human; codes }

pub add :: fn(d: *Diags, a: *Allocator, file: int, off: int, code: int, msg: string) {
    vec.push(&d.list, a, Diag.{ file = file, off = off, code = code, msg = msg })
}

// A lint diagnostic named name at line:col of display path (file: its
// source, -1 if none); a warning unless deny (lint.severity).
pub add_lint :: fn(d: *Diags, a: *Allocator, file: int, path: string, line: int, col: int, name: string, msg: string, deny: bool) {
    vec.push(&d.list, a, Diag.{ file = file, code = 0, msg = msg, name = name, path = path, line = line, col = col, warn = !deny })
    if !deny { d.warns += 1 }
}

// Sets the notes of the diagnostic added last.
pub set_notes :: fn(d: *Diags, notes: string) {
    if d.list.n > 0 { d.list.items[d.list.n - 1].notes = notes }
}

// The number of errors (diag.report.status: warnings do not count).
pub count :: fn(d: *Diags) -> int { return d.list.n - d.warns }

// The number of diagnostics, warnings included.
pub total :: fn(d: *Diags) -> int { return d.list.n }

pub release :: fn(d: *Diags, a: *Allocator) { vec.free(&d.list, a) }

// A located diagnostic, ready for sorting.
Line :: struct {
    path: string
    line: int
    col:  int
    code: int
    name: string        // a lint name ("": code)
    warn: bool
    file: int
    msg:  string
    notes: string
}

less :: fn(x: *Line, y: *Line) -> bool {
    c := str.compare(x.path, y.path)
    if c != 0 { return c < 0 }
    if x.line != y.line { return x.line < y.line }
    if x.col != y.col { return x.col < y.col }
    k := key_compare(x, y)
    if k != 0 { return k < 0 }
    return !x.warn && y.warn        // of two equal lines, the error is kept
}

// Compares the codes or names of x and y as text (an E-code as `Exxxx`).
key_compare :: fn(x: *Line, y: *Line) -> int {
    if len(x.name) == 0 && len(y.name) == 0 { return x.code - y.code }
    bx: [5]u8
    by: [5]u8
    return str.compare(key(x, &bx), key(y, &by))
}

key :: fn(l: *Line, b: *[5]u8) -> string {
    if len(l.name) > 0 { return l.name }
    s := ""
    unsafe { s, _ = str.view_bytes(code_name(l.code, b)) }
    return s
}

same_place :: fn(x: *Line, y: *Line) -> bool {
    return x.path == y.path && x.line == y.line && x.col == y.col && key_compare(x, y) == 0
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
    out[0] = 'E'
    v := code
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
        if len(g.name) > 0 {
            lines[i] = Line.{ path = g.path, line = g.line, col = g.col, name = g.name, warn = g.warn, file = g.file, msg = g.msg, notes = g.notes }
            continue
        }
        s := &srcs[g.file]
        l, c := source.line_col(s, a, g.off)
        lines[i] = Line.{ path = s.display, line = l, col = c, code = g.code, file = g.file, msg = g.msg, notes = g.notes }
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
        if err == ok { err = io.write_str(w, key(l, &cn)) }
        if err == ok { err = io.write_str(w, "\n") }
        return err
    }
    if l.warn {
        if err == ok { err = io.write_str(w, ": warning[") }
    } else {
        if err == ok { err = io.write_str(w, ": error[") }
    }
    if err == ok { err = io.write_str(w, key(l, &cn)) }
    if err == ok { err = io.write_str(w, "]: ") }
    if err == ok { err = io.write_str(w, l.msg) }
    if err == ok { err = io.write_str(w, "\n") }
    if err == ok && l.file >= 0 { err = write_source(l, srcs, a, w) }
    if err == ok { err = io.write_str(w, l.notes) }
    return err
}

// The source line of l and a caret under the column.
write_source :: fn(l: *Line, srcs: []source.Source, a: *Allocator, w: *io.Writer) -> Error {
    text := source.line_text(&srcs[l.file], a, l.line)
    if len(text) == 0 && l.col > 1 { return ok }
    err := ok
    if err == ok { err = io.write_str(w, "    ") }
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
