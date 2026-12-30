// The examples of std/diag, shown in its reference (std/STYLE.md §11).
diag :: import "std/diag"

Syntax :: error "syntax error"

test "example: diag.collector" (sys: *System) {
    c := diag.collector(sys.alloc)
    defer diag.collector_release(&c)
    sink := diag.collector_sink(&c)
    diag.report(&sink, Syntax, diag.Loc.{ file = "a.w", line = 3, col = 7 }, "expected '}'")
}

test "example: diag.writer_sink" (sys: *System) {
    sink := diag.writer_sink(sys.stderr)
    diag.report(&sink, Syntax, diag.Loc.{ file = "a.w", line = 3, col = 7 }, "expected '}'")
}
