// The tests of std/log (std/STYLE.md §12).
str :: import "std/str"
io :: import "std/io"

test "levels and the first write error" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := logger(&w, .warn)
    info(&lg, "no")
    warn(&lg, "% %", 1, "x")
    err(&lg, "e")
    debug(&lg, "no")
    lg.level = .debug
    write(&lg, .debug, "d")
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "warn 1 x\nerror e\ndebug d\n" && status(&lg) == ok)
    n := 0
    u := io.unsupported_writer(to_any(&n))
    bad := logger(&u, .info)
    info(&bad, "lost")
    assert(status(&bad) == io.Unsupported && level_name(.info) == "info")
}

test "failed: the message, the error and its causes" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := logger(&w, .warn)
    lg.prefix = "cfg: "
    d := Outer.{ path = "app.ini", cause = .{ err = core.NotFound, d = .{ op = .open, path = "app.ini" } } }
    failed(&lg, .err, Unreadable, d, "loading %", "app.ini")
    failed(&lg, .info, Unreadable, d, "not written")
    failed(&lg, .warn, core.NotFound, NoDetail.{}, "plain")
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "error cfg: loading app.ini: cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found\nwarn cfg: plain: not found\n", "%", out)
    n := 0
    u := io.unsupported_writer(to_any(&n))
    bad := logger(&u, .info)
    failed(&bad, .err, Unreadable, d, "lost")
    assert(status(&bad) == io.Unsupported)
}

Unreadable :: error "cannot read the configuration"
Outer :: struct {
    pub path:  string
    pub cause: errors.Cause(core.FsDetail)
}

trace_fail :: fn() -> Error { return Unreadable }

test "trace: the error being handled, or nothing" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := logger(&w, .info)
    trace(&lg, .err)                        // nothing held
    e := trace_fail()
    if e != ok {
        trace(&lg, .debug)                  // below the level
        trace(&lg, .warn)
    }
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(str.starts_with(out, "warn   trace of the error being handled (") && str.ends_with(out, "  (origin)\n"), "%", out)
    assert(str.find(out, ".Unreadable):\n    ") != none && str.find(out, ".trace_fail  ") != none, "%", out)
}
