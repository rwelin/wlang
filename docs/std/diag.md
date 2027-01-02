# std/diag

Diagnostic sinks (spec §18.4), for tools that report several
diagnostics per call, such as compilers and linters. A `Sink` receives
each report; `writer_sink` prints them. A single failure is described
by an error detail instead (spec §10.5).

Declarations: [`Writer`](#writer) · [`Loc`](#loc) · [`Sink`](#sink) · [`report`](#report) · [`writer_sink`](#writer_sink)

## `Writer`

```w
pub Writer :: io.Writer
```

A sink of bytes (`core.Writer`).

## `Loc`

```w
pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
```

A position in a file: lines and columns count from 1.

## `Sink`

```w
pub Sink :: struct {
    pub data:   any
    // Receives one report; the strings are valid only during the call.
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)
}
```

A receiver of diagnostics.

## `report`

```w
pub report :: fn(d: *Sink, err: Error, loc: Loc, msg: string)
```

Sends a report of err at loc with the message msg to d.

## `writer_sink`

```w
pub writer_sink :: fn(w: *Writer) -> Sink
```

Returns a sink that writes each report to w as a "FILE:LINE:COL: MSG"
line (spec std.diag.writer_sink); write errors are ignored.

Example:

```w
Syntax :: error "syntax error"

sink := diag.writer_sink(sys.stderr)
diag.report(&sink, Syntax, diag.Loc.{ file = "a.w", line = 3, col = 7 }, "expected '}'")
```

