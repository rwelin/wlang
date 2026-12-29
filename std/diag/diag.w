// std/diag — diagnostic sinks for tools that report several diagnostics
// per call (spec §18.4); a single failure is described by an error detail
// (spec §10.5).
io :: import "std/io"
fmt :: import "std/fmt"
str :: import "std/str"

pub Writer :: io.Writer

pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
pub Sink :: struct {
    pub data:   any
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)
}

pub report :: fn(d: *Sink, err: Error, loc: Loc, msg: string) {
    d.report(d.data, err, loc, msg)
}

// Keeps copies of the reports as "file:line:col: msg" lines.
pub Collector :: struct {
    alloc: *Allocator
    count: int
    text:  str.Builder
    err:   Error        // first allocation failure while collecting, or ok
}
pub collector :: fn(a: *Allocator) -> Collector {
    return Collector.{ alloc = a, text = str.builder(a) }
}

collect :: fn(data: any, err: Error, loc: Loc, msg: string) {
    c := from_any(Collector, data)
    c.count += 1
    e := fmt.append(&c.text, "%:%:%: %\n", loc.file, loc.line, loc.col, msg)
    if e != ok && c.err == ok { c.err = e }
}

pub collector_sink :: fn(c: *Collector) -> Sink {
    return Sink.{ data = to_any(c), report = collect }
}

// [stage 0 extension] Frees the collected copies.
pub collector_free :: fn(c: *Collector) {
    str.builder_free(&c.text)
    c.count = 0
}

print_report :: fn(data: any, err: Error, loc: Loc, msg: string) {
    w := from_any(Writer, data)
    _ = fmt.print(w, "%:%:%: %\n", loc.file, loc.line, loc.col, msg)
}

pub writer_sink :: fn(w: *Writer) -> Sink {
    return Sink.{ data = to_any(w), report = print_report }
}
