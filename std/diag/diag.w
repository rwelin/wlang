// std/diag — explicit error context (spec §18.4). STAGE-0 STUB.
io :: import "std/io"

pub Writer :: io.Writer

pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
pub Sink :: struct {
    pub data:   any
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)
}

pub report :: fn(d: *Sink, err: Error, loc: Loc, msg: string) {
    d.report(d.data, err, loc, msg)
}

pub Collector :: struct {
    alloc: *Allocator
    count: int
}
pub collector      :: fn(a: *Allocator) -> Collector { return Collector.{ alloc = a } }
pub collector_sink :: fn(c: *Collector) -> Sink { panic("std stub: diag.collector_sink") }
pub writer_sink    :: fn(w: *Writer) -> Sink { panic("std stub: diag.writer_sink") }
