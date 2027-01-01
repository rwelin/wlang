// The examples of std/log, shown in its reference (std/STYLE.md §11).
log :: import "std/log"
str :: import "std/str"
testing :: import "std/testing"
errors :: import "std/errors"
fs :: import "std/fs"

test "example: log" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := log.logger(&w, .info)
    lg.prefix = "build: "
    log.debug(&lg, "not written")
    log.info(&lg, "% files", 3)
    log.warn(&lg, "% is old", "a.w")
    assert(log.status(&lg) == ok)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "info build: 3 files\nwarn build: a.w is old\n")
}

test "example: log.Logger" (sys: *System) {
    // with a clock, each line starts with the time
    fc := testing.FakeClock.{ wall = 1_700_000_000_000_000_000 }
    c := testing.clock(&fc)
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := log.logger(&w, .debug)
    lg.clock = &c
    log.err(&lg, "disk full")
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "2023-11-14T22:13:20Z error disk full\n")
}

// A layer's error that keeps the error it handled (`errors.Cause`).
Unreadable :: error "cannot read the configuration"
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}

test "example: log.failed" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    w := str.builder_writer(&b)
    lg := log.logger(&w, .info)
    d := LoadDetail.{ path = "app.ini", cause = .{ err = fs.NotFound, d = .{ op = .open, path = "app.ini" } } }
    log.failed(&lg, .err, Unreadable, d, "loading %", d.path)
    out := str.finish(&b)
    defer str.free(sys.alloc, out)
    assert(out == "error loading app.ini: cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found\n")
}
