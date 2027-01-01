fmt :: import "std/fmt"
io  :: import "std/io"

BadDigit :: error "not a decimal digit"
TooLarge :: error "number too large"

NumberDetail :: struct {
    offset: int         // for BadDigit: where
    max:    int         // for TooLarge: the largest value allowed
}

// The value of the decimal number s, which must be at most max.
parse_small :: fn(s: string, max: int) -> (int, Error(NumberDetail)) {
    n := 0
    for c, i in s {
        if c < '0' || c > '9' { return _, BadDigit, .{ offset = i } }
        n = n * 10 + cast(int, c) - '0'
        if n > max { return _, TooLarge, .{ max = max } }
    }
    return n, ok
}

show :: fn(w: *io.Writer, err: Error, d: NumberDetail) -> Error {
    switch err {
    case BadDigit: return fmt.print(w, "byte %: %", d.offset, error_message(err))
    case TooLarge: return fmt.print(w, "% (at most %)", error_message(err), d.max)
    else:          return io.write_str(w, error_message(err))
    }
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "42", "4x2", "300" }
    for s in inputs {
        n := parse_small(s, 255) else err, d {
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "%: %\n", s, n)
    }
    return 0
}
