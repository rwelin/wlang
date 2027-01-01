// out.w: `Out`, an output that keeps its first error (spec std.fmt.out).

// An output that keeps the first error of its writer: `put` writes until
// a write fails and does nothing afterwards, and `out_error` returns that
// error, so a program checks it once, where it decides its exit status.
pub Out :: struct {
    w:   *Writer
    err: Error
}

// Returns an output that writes to w.
//
// w must outlive it.
pub out :: fn(w: *Writer) -> Out { return Out.{ w = w } }

// Writes format with its placeholders replaced, as `print` writes it, to
// o's writer; nothing if an earlier write of o failed.
pub put :: fn(o: *Out, format: string, args: ..any)
    requires placeholders(format) == len(args)
{
    if o.err == ok { o.err = print(o.w, format, ..args) }
}

// Returns the first error of o's writer; `ok` if every write succeeded.
//
// Pure.
pub out_error :: fn(o: *Out) -> Error { return o.err }

// Returns a Writer that writes to o as `put` does: nothing after the
// first error, which it keeps in o and returns from every later call.
//
// o must outlive it.
pub out_writer :: fn(o: *Out) -> Writer {
    return Writer.{ data = to_any(o), write = out_write, write_str = out_write_str }
}

out_write :: fn(data: any, b: []u8) -> Error {
    o := from_any(Out, data)
    if o.err == ok { o.err = o.w.write(o.w.data, b) }
    return o.err
}

out_write_str :: fn(data: any, s: string) -> Error {
    o := from_any(Out, data)
    if o.err == ok { o.err = o.w.write_str(o.w.data, s) }
    return o.err
}
