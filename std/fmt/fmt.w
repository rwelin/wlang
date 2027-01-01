// std/fmt: formatted output (spec §18.4). In a format string, each "%"
// is replaced by the next argument, written as `write_any` writes it, and
// "%%" is a literal "%". The number of arguments is checked at compile
// time for a literal format; their types are not (std.fmt.write_any).
//
// Width, base and precision are not part of the format: an argument
// wrapped by `hex`, `pad`, `fixed`, `quoted`, `hex_bytes` or `custom` is
// written as the wrapper says, `fmt.print(w, "% %", fmt.pad(6, n),
// fmt.fixed(t, 3))`. `sprint` returns the text as a new string.
//
// An `Out` keeps the first error of its writer, so a program that prints
// many lines checks once: `o := fmt.out(sys.stdout)`, `fmt.put(&o, …)` for
// each, then `fmt.out_error(&o)`.
//
// `print` and `write_any` are the program of conformance test 22-examples/
// run_22_9.w, extended to every integer width, f32 and the wrappers.
io    :: import "std/io"
str   :: import "std/str"
value :: import "std/rt/value"

// A sink of bytes (`core.Writer`).
pub Writer :: io.Writer

// Returns the number of "%" placeholders in format ("%%" is not one).
//
// Pure.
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

// Writes format to w with each placeholder replaced by the next argument.
//
// Errors: the writer's.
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
        io.write_str(w, format[start..i]) else return    // '%' is ASCII: always a boundary
        if i + 1 < len(format) && format[i + 1] == '%' {
            start = i + 1                            // the second '%' is printed literally
            i += 2
            continue
        }
        write_any(w, args[next]) else return
        next += 1
        i += 1
        start = i
    }
    return io.write_str(w, format[start..])
}

// Writes one value to w as `print` formats it, by the rule that
// `assert` and `panic` messages use too: integers in decimal, floats as `write_float` (an f32 at its own precision), strings
// verbatim, runes as UTF-8, `true` or `false`, an `Error` as its name, an
// enum as its member name, an optional as `none` or its value, arrays and
// slices as `[1, 2]`, structs as `.{x = 1, y = 2}`, unions as `.v(1)`
// (inside these, strings and runes quoted and enums as `.name`), and
// pointers, `any` and function values as "<" type name ">"; the wrappers
// of this module as their functions say.
//
// Errors: the writer's.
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
    case i32(v):
        return write_int(w, cast(i64, v))
    case i16(v):
        return write_int(w, cast(i64, v))
    case i8(v):
        return write_int(w, cast(i64, v))
    case u32(v):
        return write_uint(w, cast(u64, v))
    case u16(v):
        return write_uint(w, cast(u64, v))
    case u8(v):
        return write_uint(w, cast(u64, v))
    case f32(v):
        return value.write_float(w, cast(f64, v), 32)
    case Wrapped(p):
        q := p
        return q.write(w, &q)
    else:
        // enums, optionals, arrays, slices, structs, unions, distinct
        // types and the rest (formatter is none when the program has no
        // value of a type the table describes)
        if f := value.formatter() { return f(w, a) }
        return print(w, "<%>", any_type_name(a))
    }
}

// Appends format with its placeholders replaced, as `print` writes it, to
// the builder b.
//
// Errors: `OutOfMemory`.
pub append :: fn(b: *str.Builder, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    w := str.builder_writer(b)
    return print(&w, format, ..args)
}

// Writes x in decimal to w.
//
// Errors: the writer's.
pub write_int :: fn(w: *Writer, x: i64) -> Error { return value.write_int(w, x) }

// Writes x in decimal to w.
//
// Errors: the writer's.
pub write_uint :: fn(w: *Writer, x: u64) -> Error { return value.write_uint(w, x) }

// Writes x to w in the shortest decimal form that reads back as x: "1.5",
// "100.0", "1.0e+20", "nan", "inf", "-inf" (spec trap.format.float).
//
// Errors: the writer's.
pub write_float :: fn(w: *Writer, x: f64) -> Error { return value.write_float(w, x, 64) }

// Writes the UTF-8 encoding of r to w.
//
// Errors: the writer's.
pub write_rune :: fn(w: *Writer, r: rune) -> Error { return value.write_rune(w, r) }
