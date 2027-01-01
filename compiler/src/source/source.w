// source: one source file — its bytes, its paths and a line table that maps
// byte offsets to `line:column` positions (spec lex.src.position: lines and
// columns from 1, columns in bytes, a tab is one byte).
str :: import "std/str"
vec :: import "vec"

pub Source :: struct {
    pub path:    string     // the path used to read the file
    pub display: string     // the display path (spec diag.loc.path)
    pub bytes:   []u8
    lines:       vec.Vec(u32)   // start offset of each line; built on demand
    have_lines:  bool
}

pub make :: fn(path: string, display: string, bytes: []u8) -> Source {
    return Source.{ path = path, display = display, bytes = bytes }
}

pub release :: fn(s: *Source, a: *Allocator) {
    vec.free(&s.lines, a)
    s.have_lines = false
}

build_lines :: fn(s: *Source, a: *Allocator) {
    vec.push(&s.lines, a, 0)
    b := s.bytes
    for i in 0..len(b) {
        if b[i] == '\n' { vec.push(&s.lines, a, cast(u32, i + 1)) }
    }
    s.have_lines = true
}

// The 1-based line and column of byte offset `off` (0 <= off <= len(bytes);
// the offset len(bytes) is the position just after the last byte).
pub line_col :: fn(s: *Source, a: *Allocator, off: int) -> (line: int, col: int) {
    if !s.have_lines { build_lines(s, a) }
    // the last line start <= off
    lo := 0
    hi := s.lines.n
    while hi - lo > 1 {
        mid := (lo + hi) / 2
        if cast(int, s.lines.items[mid]) <= off { lo = mid } else { hi = mid }
    }
    return lo + 1, off - cast(int, s.lines.items[lo]) + 1
}

// Writes "PATH:LINE:COL" of byte offset off (PATH: the display path).
pub write_pos :: fn(b: *str.Builder, s: *Source, a: *Allocator, off: int) {
    line, col := line_col(s, a, off)
    write_at(b, s.display, cast(i64, line), cast(i64, col))
}

// Writes "LINE:COL" of byte offset off.
pub write_line_col :: fn(b: *str.Builder, s: *Source, a: *Allocator, off: int) {
    line, col := line_col(s, a, off)
    _ = str.append_int(b, cast(i64, line))
    _ = str.append(b, ":")
    _ = str.append_int(b, cast(i64, col))
}

// Writes "PATH:LINE:COL".
pub write_at :: fn(b: *str.Builder, path: string, line: i64, col: i64) {
    _ = str.append(b, path)
    _ = str.append(b, ":")
    _ = str.append_int(b, line)
    _ = str.append(b, ":")
    _ = str.append_int(b, col)
}

// The text of line `line` (1-based), without its LF (and a CR before it).
pub line_text :: fn(s: *Source, a: *Allocator, line: int) -> []u8 {
    if !s.have_lines { build_lines(s, a) }
    if line < 1 || line > s.lines.n { return s.bytes[..0] }
    start := cast(int, s.lines.items[line - 1])
    end := len(s.bytes)
    if line < s.lines.n { end = cast(int, s.lines.items[line]) - 1 }
    if end > start && s.bytes[end - 1] == '\r' { end -= 1 }
    return s.bytes[start..end]
}

test "line_col" (sys: *System) {
    text := [7]u8.{ 'a', '\n', '\t', 'b', '\n', '\n', 'c' }
    s := make("f.w", "f.w", text[..])
    defer release(&s, sys.alloc)
    l, c := line_col(&s, sys.alloc, 0)
    assert(l == 1 && c == 1)
    l, c = line_col(&s, sys.alloc, 1)
    assert(l == 1 && c == 2)
    l, c = line_col(&s, sys.alloc, 3)
    assert(l == 2 && c == 2)
    l, c = line_col(&s, sys.alloc, 5)
    assert(l == 3 && c == 1)
    l, c = line_col(&s, sys.alloc, 7)
    assert(l == 4 && c == 2)
    t2 := line_text(&s, sys.alloc, 2)
    t3 := line_text(&s, sys.alloc, 3)
    assert(len(t2) == 2 && len(t3) == 0)
}
