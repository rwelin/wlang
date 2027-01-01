// rules: std.errors.show std.errors.std_details decl.tag.value
// kind: run
// errors.show writes each level on its own line: a level by the
// formatter its detail type's tag names, or the message and the fallback
// form of its pub fields (causes left out); NoDetail and ok. std's details
// are shown by their modules' show.
errors :: import "std/errors"
fmt    :: import "std/fmt"
fs     :: import "std/fs"
str    :: import "std/str"

BadLine :: error "malformed line"
NoConfig :: error "cannot read the configuration"

#tag errors.shown_by(Line, show_line)
Line :: struct { pub n: int }
show_line :: fn(w: *errors.Writer, err: Error, d: Line) -> Error {
    return fmt.print(w, "line %: %", d.n, error_message(err))
}

Kind :: union { none_; at: Line; code: int }
Config :: struct {
    pub path:  string
    pub kind:  Kind
    pub tries: [2]int
    pub limit: ?int
    secret:    int
    pub cause: errors.Cause(fs.Detail)
}
Only :: struct { pub cause: errors.Cause(Line) }

main :: fn(sys: *System) -> int {
    w := sys.stdout
    o := fmt.out(w)
    ow := fmt.out_writer(&o)
    _ = errors.show(&ow, BadLine, Line.{ n = 3 })
    fmt.put(&o, "\n")
    _ = errors.show(&ow, BadLine, NoDetail.{})
    fmt.put(&o, "\n")
    _ = errors.show(&ow, ok, Line.{})
    fmt.put(&o, "\n")
    _ = errors.show(&ow, BadLine, 42)
    fmt.put(&o, "\n")
    c := Config.{ path = "app.ini", kind = .at(.{ n = 7 }), tries = .{ 1, 2 }, secret = 9,
        cause = .{ err = fs.NotFound, d = .{ op = .open, path = "app.ini" } } }
    _ = errors.show(&ow, NoConfig, c)
    fmt.put(&o, "\n")
    _ = errors.show_one(&ow, NoConfig, c)
    fmt.put(&o, "\n")
    _ = errors.show(&ow, NoConfig, Only.{ cause = .{ err = BadLine, d = .{ n = 1 } } })
    fmt.put(&o, "\n")
    _ = errors.show(&ow, NoConfig, Only.{})
    fmt.put(&o, "\n")
    _ = errors.show(&ow, str.InvalidUtf8, str.Detail.{ offset = 5 })
    fmt.put(&o, "\n")
    if fmt.out_error(&o) != ok { return 1 }
    return 0
}
