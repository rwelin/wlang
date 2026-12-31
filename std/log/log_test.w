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
