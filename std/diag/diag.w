// std/diag: diagnostic sinks (spec §18.4), for tools that report several
// diagnostics per call, such as compilers and linters. A `Sink` receives
// each report; `writer_sink` prints them. A single failure is described
// by an error detail instead (spec §10.5).
io :: import "std/io"
fmt :: import "std/fmt"

// A sink of bytes (`core.Writer`).
pub Writer :: io.Writer

// A position in a file: lines and columns count from 1.
pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
// A receiver of diagnostics.
pub Sink :: struct {
    pub data:   any
    // Receives one report; the strings are valid only during the call.
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)
}

// Sends a report of err at loc with the message msg to d.
pub report :: fn(d: *Sink, err: Error, loc: Loc, msg: string) {
    d.report(d.data, err, loc, msg)
}

print_report :: fn(data: any, err: Error, loc: Loc, msg: string) {
    w := from_any(Writer, data)
    _ = fmt.print(w, "%:%:%: %\n", loc.file, loc.line, loc.col, msg)
}

// Returns a sink that writes each report to w as a "FILE:LINE:COL: MSG"
// line (spec std.diag.writer_sink); write errors are ignored.
pub writer_sink :: fn(w: *Writer) -> Sink {
    return Sink.{ data = to_any(w), report = print_report }
}
