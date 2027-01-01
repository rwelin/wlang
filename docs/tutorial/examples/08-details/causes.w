errors :: import "std/errors"
fmt    :: import "std/fmt"
fs     :: import "std/fs"
io     :: import "std/io"
str    :: import "std/str"

NoPort :: error "no port setting"
ConfigUnreadable :: error "cannot read the configuration"

// The detail of find_port: the line, shown by show_line.
#tag errors.shown_by(LineDetail, show_line)
LineDetail :: struct { pub line: int }

show_line :: fn(w: *io.Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "line %: %", d.line, error_message(err))
}

find_port :: fn(text: string) -> (int, Error(LineDetail)) {
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.starts_with(line, "port=") {
            port := str.parse_int(line[5..], 10) else err { return _, err, .{ line = n } }
            return port, ok
        }
    }
    return _, NoPort, .{ line = n }
}

// The detail of load: the path, and the error load handled.
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}

load :: fn(f: *fs.Fs, a: *Allocator, path: string) -> (string, Error(LoadDetail)) {
    text := fs.read_text(f, a, path) else err, d {
        return _, ConfigUnreadable, .{ path = path, cause = .{ err = err, d = d } }
    }
    return text, ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    _, err, d := find_port("host=a\nname=b\n")
    _ = errors.show(w, err, d)                  // the tag names show_line
    _ = io.write_str(w, "\n")

    _, err2, d2 := load(sys.fs, sys.alloc, "missing.ini")
    _ = errors.show(w, err2, d2)                // the message, the fields, then the cause
    _ = io.write_str(w, "\n")
    if errors.is(err2, d2, fs.NotFound) {
        _ = io.write_str(w, "no file: using the defaults\n")
    }
    if fd := errors.find(d2, fs.Detail) {
        _ = fmt.print(w, "the path that failed: %\n", fd.path)
    }
    return 0
}
