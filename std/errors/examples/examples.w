// The examples of std/errors, shown in its reference (std/STYLE.md §11).
errors :: import "std/errors"
fmt    :: import "std/fmt"
fs     :: import "std/fs"
str    :: import "std/str"
testing :: import "std/testing"

// A module's detail type, shown by its own formatter.
BadLine :: error "malformed line"
#tag errors.shown_by(LineDetail, show_line)
LineDetail :: struct { pub line: int }
show_line :: fn(w: *errors.Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "line %: %", d.line, error_message(err))
}

test "example: errors.shown_by" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e := errors.show(&w, BadLine, LineDetail.{ line = 3 })
    assert(e == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "line 3: malformed line")
}

// A layer that returns an error of its own keeps the one it handled.
ConfigUnreadable :: error "cannot read the configuration"
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}
load :: fn(f: *fs.Fs, a: *Allocator, p: string) -> ([]u8, Error(LoadDetail)) {
    data := fs.read_all(f, a, p) else err, d {
        return _, ConfigUnreadable, .{ path = p, cause = .{ err = err, d = d } }
    }
    return data, ok
}

test "example: errors.Cause" (sys: *System) {
    m := testing.mem_files(sys.alloc)
    defer testing.mem_files_release(&m)
    f := testing.fs(&m)
    _, err, d := load(&f, sys.alloc, "app.ini")
    assert(err == ConfigUnreadable && errors.is(err, d, fs.NotFound) && errors.depth(d) == 2)
    if fd := errors.find(d, fs.Detail) { assert(fd.op == .open) }
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e := errors.show(&w, err, d)
    assert(e == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found")
}

test "example: errors.List" (sys: *System) {
    buf: [8]errors.Cause(LineDetail)
    l := errors.list(buf[..])
    for n in [3]int.{ 2, 5, 9 } { errors.add(&l, BadLine, .{ line = n }) }
    assert(errors.first(&l) == BadLine)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    e := errors.show_list(&w, &l)
    assert(e == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "line 2: malformed line\nline 5: malformed line\nline 9: malformed line")
}
