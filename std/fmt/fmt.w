// std/fmt (spec §18.4). The formatting functions are the code of spec §22.9;
// the writers of single numbers are STAGE-0 STUBS.
io  :: import "std/io"
str :: import "std/str"

pub Writer :: io.Writer

pub placeholders :: fn(format: string) -> int {
    n := 0
    i := 0
    while i < len(format) {
        if format[i] == '%' {
            if i + 1 < len(format) && format[i + 1] == '%' {
                i += 2
                continue
            }
            n += 1
        }
        i += 1
    }
    return n
}

pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    next := 0
    start := 0
    i := 0
    while i < len(format) {
        if format[i] != '%' {
            i += 1
            continue
        }
        err := io.write_str(w, format[start..i])     // '%' is ASCII: always a boundary
        if err != ok { return err }
        if i + 1 < len(format) && format[i + 1] == '%' {
            start = i + 1                            // the second '%' is printed literally
            i += 2
            continue
        }
        err = write_any(w, args[next])
        if err != ok { return err }
        next += 1
        i += 1
        start = i
    }
    return io.write_str(w, format[start..])
}

pub write_any :: fn(w: *Writer, a: any) -> Error {
    switch a {
    case i64(v):
        return write_int(w, v)
    case u64(v):
        return write_uint(w, v)
    case f64(v):
        return write_float(w, v)
    case string(v):
        return io.write_str(w, v)
    case rune(r):
        return write_rune(w, r)
    case bool(v):
        if v { return io.write_str(w, "true") }
        return io.write_str(w, "false")
    case Error(e):
        return io.write_str(w, error_name(e))
    else:
        return print(w, "<%>", any_type_name(a))
    }
}

pub append :: fn(b: *str.Builder, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    panic("std stub: fmt.append")
}

pub write_int   :: fn(w: *Writer, x: i64) -> Error { panic("std stub: fmt.write_int") }
pub write_uint  :: fn(w: *Writer, x: u64) -> Error { panic("std stub: fmt.write_uint") }
pub write_float :: fn(w: *Writer, x: f64) -> Error { panic("std stub: fmt.write_float") }
pub write_rune  :: fn(w: *Writer, r: rune) -> Error { panic("std stub: fmt.write_rune") }
