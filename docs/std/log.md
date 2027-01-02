# std/log

Leveled log lines to a `Writer`. A `Logger` is plain state the
program passes to whatever logs (there is no global logger): the
writer, the least level it writes, a prefix, and optionally a clock
that stamps each line with the UTC time. A line is
`[TIME ]LEVEL PREFIXMESSAGE` and a newline, the message formatted by
`fmt.print`; `failed` adds an error with its detail and causes
(`errors.show`), `trace` the path of the error being handled
(`errors.write_trace`). A write error does not stop the program: the logger keeps
the first one, which `status` returns.

Errors: the writer's, through `status`.

```w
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
```

Declarations: [`Writer`](#writer) · [`Clock`](#clock) · [`Level`](#level) · [`Logger`](#logger) · [`logger`](#logger-1) · [`write`](#write) · [`failed`](#failed) · [`trace`](#trace) · [`debug`](#debug) · [`info`](#info) · [`warn`](#warn) · [`err`](#err) · [`status`](#status) · [`level_name`](#level_name)

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`).

## `Clock`

```w
pub Clock :: core.Clock
```

A clock (`core.Clock`).

## `Level`

```w
pub Level :: enum { debug; info; warn; err }
```

How important a line is, from least to most (`err` because `error` is a
keyword).

## `Logger`

```w
pub Logger :: struct {
    pub level:  Level       // lines below this level are not written
    pub prefix: string      // written after the level, e.g. "build: "
    pub clock:  ?*Clock     // if set, lines start with its wall time (RFC 3339, UTC)
    // … internal fields
}
```

A logger: where lines go and which ones.

Example:

```w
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
```

## `logger`

```w
pub logger :: fn(w: *Writer, level: Level) -> Logger
```

Returns a logger that writes lines of level and above to w.

w must outlive it.

## `write`

```w
pub write :: fn(lg: *Logger, lv: Level, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes a line of level lv: the message is format with args, as
`fmt.print` writes them; nothing if lv is below lg.level.

## `failed`

```w
pub failed :: fn(lg: *Logger, lv: Level, err: Error, d: $D, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes an entry of level lv for the error err with its detail d: the
line `[TIME ]LEVEL PREFIXMESSAGE: TEXT`, where MESSAGE is format with
args and TEXT is what `errors.show` writes for err and d, so each cause
continues the entry on a line that starts with two spaces. Nothing if lv
is below lg.level.

Log an error once, where it is handled (a request handler, `main`, a
task's top level), not in the functions that pass it up.

Example:

```w
// A layer's error that keeps the error it handled (`errors.Cause`).
Unreadable :: error "cannot read the configuration"
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}

b := str.builder(sys.alloc)
defer str.builder_release(&b)
w := str.builder_writer(&b)
lg := log.logger(&w, .info)
d := LoadDetail.{ path = "app.ini", cause = .{ err = fs.NotFound, d = .{ op = .open, path = "app.ini" } } }
log.failed(&lg, .err, Unreadable, d, "loading %", d.path)
out := str.finish(&b)
defer str.free(sys.alloc, out)
assert(out == "error loading app.ini: cannot read the configuration .{path = \"app.ini\"}\n  caused by: open app.ini: not found\n")
```

## `trace`

```w
pub trace :: fn(lg: *Logger, lv: Level)
```

Writes an entry of level lv for the error being handled (spec §10.4):
the line `[TIME ]LEVEL PREFIX  trace of the error being handled (CODE):`
followed by the lines `errors.write_trace` writes, each beginning with
four spaces. Nothing if no error is being handled or lv is below
lg.level.

```
else err, d {
    log.failed(&lg, .err, err, d, "loading %", path)
    log.trace(&lg, .debug)
    continue
}
```

## `debug`

```w
pub debug :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes a line of level debug (`write`).

## `info`

```w
pub info :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes a line of level info (`write`).

## `warn`

```w
pub warn :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes a line of level warn (`write`).

## `err`

```w
pub err :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
```

Writes a line of level err (`write`).

## `status`

```w
pub status :: fn(lg: *Logger) -> Error
```

Returns the first error of a write to the logger's writer, or ok.

Pure.

## `level_name`

```w
pub level_name :: fn(lv: Level) -> string
```

Returns the name of lv as lines show it: "debug", "info", "warn", "error".

Pure.

