// rules: conf.impl.accept
// kind: run
// example: 22_9.w
// spec 22.9 Variadic functions and fmt.print in W, completed with the
// write_* helpers the excerpt leaves out and a main
io :: import "std/io"

pub sum :: fn(xs: ..int) -> int {
    total := 0
    for x in xs {
        total += x
    }
    return total
}

// sum(1, 2, 3) == 6;  sum() == 0;  sum(..some_slice)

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

fmt :: import "std/fmt"
Writer :: io.Writer

write_int :: fn(w: *Writer, v: i64) -> Error { return fmt.print(w, "%", v) }
write_uint :: fn(w: *Writer, v: u64) -> Error { return fmt.print(w, "%", v) }
write_float :: fn(w: *Writer, v: f64) -> Error { return fmt.print(w, "%", v) }
write_rune :: fn(w: *Writer, r: rune) -> Error { return fmt.print(w, "%", r) }

main :: fn(sys: *System) -> int {
    xs := [_]int.{ 4, 5, 6 }
    _ = print(sys.stdout, "% % % %\n", sum(1, 2, 3), sum(), sum(..xs[..]), placeholders("a%b%%c%"))
    _ = print(sys.stdout, "%, %, %, %, 100%%\n", 2.5, "str", true, cast(u64, 7))
    _ = print(sys.stdout, "% %\n", ok, 'x')
    return 0
}
