// std/log: leveled log lines to a `Writer`. A `Logger` is plain state the
// program passes to whatever logs (there is no global logger): the
// writer, the least level it writes, a prefix, and optionally a clock
// that stamps each line with the UTC time. A line is
// `[TIME ]LEVEL PREFIXMESSAGE` and a newline, the message formatted by
// `fmt.print`; `failed` adds an error with its detail and causes
// (`errors.show`), `trace` the path of the error being handled
// (`errors.write_trace`). A write error does not stop the program: the logger keeps
// the first one, which `status` returns.
//
// Errors: the writer's, through `status`.
core :: import "std/core"
errors :: import "std/errors"
fmt :: import "std/fmt"
time :: import "std/time"

// A sink of bytes (`core.Writer`).
pub Writer :: core.Writer
// A clock (`core.Clock`).
pub Clock :: core.Clock

// How important a line is, from least to most (`err` because `error` is a
// keyword).
pub Level :: enum { debug; info; warn; err }

// A logger: where lines go and which ones.
pub Logger :: struct {
    w:          *Writer
    pub level:  Level       // lines below this level are not written
    pub prefix: string      // written after the level, e.g. "build: "
    pub clock:  ?*Clock     // if set, lines start with its wall time (RFC 3339, UTC)
    first:      Error       // the first write error
}

// Returns a logger that writes lines of level and above to w.
//
// w must outlive it.
pub logger :: fn(w: *Writer, level: Level) -> Logger {
    return Logger.{ w = w, level = level }
}

// Writes a line of level lv: the message is format with args, as
// `fmt.print` writes them; nothing if lv is below lg.level.
pub write :: fn(lg: *Logger, lv: Level, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    if cast(int, lv) < cast(int, lg.level) { return }
    o := start(lg, lv)
    fmt.put(&o, format, ..args)
    fmt.put(&o, "\n")
    if lg.first == ok { lg.first = fmt.out_error(&o) }
}

// Writes an entry of level lv for the error err with its detail d: the
// line `[TIME ]LEVEL PREFIXMESSAGE: TEXT`, where MESSAGE is format with
// args and TEXT is what `errors.show` writes for err and d, so each cause
// continues the entry on a line that starts with two spaces. Nothing if lv
// is below lg.level.
//
// Log an error once, where it is handled (a request handler, `main`, a
// task's top level), not in the functions that pass it up.
pub failed :: fn(lg: *Logger, lv: Level, err: Error, d: $D, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    if cast(int, lv) < cast(int, lg.level) { return }
    o := start(lg, lv)
    fmt.put(&o, format, ..args)
    fmt.put(&o, ": ")
    ow := fmt.out_writer(&o)
    _ = errors.show(&ow, err, d)        // kept in o
    fmt.put(&o, "\n")
    if lg.first == ok { lg.first = fmt.out_error(&o) }
}

// Writes an entry of level lv for the error being handled (spec §10.4):
// the line `[TIME ]LEVEL PREFIX  trace of the error being handled (CODE):`
// followed by the lines `errors.write_trace` writes, each beginning with
// four spaces. Nothing if no error is being handled or lv is below
// lg.level.
//
// ```
// else err, d {
//     log.failed(&lg, .err, err, d, "loading %", path)
//     log.trace(&lg, .debug)
//     continue
// }
// ```
pub trace :: fn(lg: *Logger, lv: Level) {
    if cast(int, lv) < cast(int, lg.level) { return }
    buf: [1]errors.Entry
    es, inc := errors.trace(buf[..])
    if len(es) == 0 && !inc { return }
    o := start(lg, lv)
    if len(es) > 0 {
        fmt.put(&o, "  trace of the error being handled (%):\n", error_name(es[0].code))
    } else {
        fmt.put(&o, "  trace of the error being handled:\n")
    }
    ow := fmt.out_writer(&o)
    _ = errors.write_trace(&ow)         // kept in o
    if lg.first == ok { lg.first = fmt.out_error(&o) }
}

// The output of a new line of level lv, after its time, level and prefix.
start :: fn(lg: *Logger, lv: Level) -> fmt.Out {
    // each line is tried, even after a failed one; the first error is kept
    o := fmt.out(lg.w)
    if c := lg.clock {
        t := time.from_unix_ns(time.wall_ns(c), 0)
        ow := fmt.out_writer(&o)
        _ = time.format_rfc3339(&ow, t)     // kept in o
        fmt.put(&o, " ")
    }
    fmt.put(&o, "% %", level_name(lv), lg.prefix)
    return o
}

// Writes a line of level debug (`write`).
pub debug :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    write(lg, .debug, format, ..args)
}

// Writes a line of level info (`write`).
pub info :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    write(lg, .info, format, ..args)
}

// Writes a line of level warn (`write`).
pub warn :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    write(lg, .warn, format, ..args)
}

// Writes a line of level err (`write`).
pub err :: fn(lg: *Logger, format: string, args: ..any)
    requires fmt.placeholders(format) == len(args)
{
    write(lg, .err, format, ..args)
}

// Returns the first error of a write to the logger's writer, or ok.
//
// Pure.
pub status :: fn(lg: *Logger) -> Error { return lg.first }

// Returns the name of lv as lines show it: "debug", "info", "warn", "error".
//
// Pure.
pub level_name :: fn(lv: Level) -> string {
    switch lv {
    case .debug: return "debug"
    case .info: return "info"
    case .warn: return "warn"
    case .err: return "error"
    }
}
