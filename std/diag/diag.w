// std/diag: diagnostic sinks (spec §18.4), for tools that report several
// diagnostics per call, such as compilers and linters. A `Sink` receives
// each report at a `Loc`; `report` sends one. A single failure is
// described by an error detail instead (spec §10.5).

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
