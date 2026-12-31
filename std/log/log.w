// std/log: leveled log lines to a `Writer`. A `Logger` is plain state the
// program passes to whatever logs (there is no global logger): the
// writer, the least level it writes, a prefix, and optionally a clock
// that stamps each line with the UTC time. A line is
// `[TIME ]LEVEL PREFIXMESSAGE` and a newline, the message formatted by
// `fmt.print`. A write error does not stop the program: the logger keeps
// the first one, which `status` returns.
//
// Errors: the writer's, through `status`.
core :: import "std/core"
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
    e := ok
    if c := lg.clock {
        t := time.from_unix_ns(time.wall_ns(c), 0)
        if t.date.year >= 0 && t.date.year <= 9999 { e = time.format_rfc3339(lg.w, t) }
        if e == ok { e = lg.w.write_str(lg.w.data, " ") }
    }
    if e == ok { e = lg.w.write_str(lg.w.data, level_name(lv)) }
    if e == ok { e = lg.w.write_str(lg.w.data, " ") }
    if e == ok { e = lg.w.write_str(lg.w.data, lg.prefix) }
    if e == ok { e = fmt.print(lg.w, format, ..args) }
    if e == ok { e = lg.w.write_str(lg.w.data, "\n") }
    if e != ok && lg.first == ok { lg.first = e }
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
