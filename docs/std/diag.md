# std/diag

Diagnostic sinks (spec §18.4), for tools that report several
diagnostics per call, such as compilers and linters. A `Sink` receives
each report; `writer_sink` prints them, `collector` keeps copies. A
single failure is described by an error detail instead (spec §10.5).

Declarations: [`Writer`](#writer) · [`Loc`](#loc) · [`Sink`](#sink) · [`report`](#report) · [`Collector`](#collector) · [`collector`](#collector-1) · [`collector_sink`](#collector_sink) · [`collector_release`](#collector_release) · [`writer_sink`](#writer_sink)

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

## `Collector`

```w
pub Collector :: struct { … }
```

A sink that keeps copies of the reports, as "file:line:col: msg" lines.

Make one with `collector` and free it with `collector_release`.

## `collector`

```w
pub collector :: fn(a: *Allocator) -> Collector
```

Returns an empty Collector that allocates from a.

Example:

```w
Syntax :: error "syntax error"

c := diag.collector(sys.alloc)
defer diag.collector_release(&c)
sink := diag.collector_sink(&c)
diag.report(&sink, Syntax, diag.Loc.{ file = "a.w", line = 3, col = 7 }, "expected '}'")
```

## `collector_sink`

```w
pub collector_sink :: fn(c: *Collector) -> Sink
```

Returns the sink of c.

## `collector_release`

```w
pub collector_release :: fn(c: *Collector)
```

Frees the copies c keeps and leaves it empty.

## `writer_sink`

```w
pub writer_sink :: fn(w: *Writer) -> Sink
```

Returns a sink that writes each report to w as a "FILE:LINE:COL: MSG"
line (spec std.diag.writer_sink); write errors are ignored.

Example:

```w
sink := diag.writer_sink(sys.stderr)
diag.report(&sink, Syntax, diag.Loc.{ file = "a.w", line = 3, col = 7 }, "expected '}'")
```

