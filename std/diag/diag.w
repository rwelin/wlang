// std/diag: diagnostic sinks (spec §18.4), for tools that report several
// diagnostics per call, such as compilers and linters. A `Sink` receives
// each report; `writer_sink` prints them, `collector` keeps copies. A
// single failure is described by an error detail instead (spec §10.5).
io :: import "std/io"
fmt :: import "std/fmt"
str :: import "std/str"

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

// A sink that keeps copies of the reports, as "file:line:col: msg" lines.
//
// Make one with `collector` and free it with `collector_release`.
pub Collector :: struct {
    alloc: *Allocator
    count: int
    text:  str.Builder
    err:   Error        // first allocation failure while collecting, or ok
}
// Returns an empty Collector that allocates from a.
pub collector :: fn(a: *Allocator) -> Collector {
    return Collector.{ alloc = a, text = str.builder(a) }
}

collect :: fn(data: any, err: Error, loc: Loc, msg: string) {
    c := from_any(Collector, data)
    c.count += 1
    e := fmt.append(&c.text, "%:%:%: %\n", loc.file, loc.line, loc.col, msg)
    if e != ok && c.err == ok { c.err = e }
}

// Returns the sink of c.
pub collector_sink :: fn(c: *Collector) -> Sink {
    return Sink.{ data = to_any(c), report = collect }
}

// Frees the copies c keeps and leaves it empty.
pub collector_release :: fn(c: *Collector) {
    str.builder_release(&c.text)
    c.count = 0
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
