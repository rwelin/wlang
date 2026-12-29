fmt :: import "std/fmt"
io  :: import "std/io"

pub BadDigit :: error "not a decimal digit"
pub Empty    :: error "empty input"

// How parse_uint failed: where, and what it found there.
pub DigitDetail :: struct {
    pub offset: int
    pub found:  rune
}

parse_uint :: fn(s: string) -> (value: int, err: Error(DigitDetail)) {
    if len(s) == 0 { return _, Empty }      // no detail: it is zero
    n := 0
    for c, i in s {
        if c < '0' || c > '9' {
            return _, BadDigit, DigitDetail.{ offset = i, found = c }
        }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

// Each module with a detail type writes one of these.
show :: fn(w: *io.Writer, err: Error, d: DigitDetail) -> Error {
    if err != BadDigit { return io.write_str(w, error_message(err)) }
    return fmt.print(w, "offset %: % (found '%')", d.offset, error_message(err), d.found)
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "1234", "", "12x4" }
    for s in inputs {
        v, err, d := parse_uint(s)          // N+1 results: also the detail
        switch err {
        case ok:    _ = fmt.print(sys.stdout, "parsed %\n", v)
        case Empty: _ = fmt.print(sys.stdout, "skipping empty input\n")
        else:
            _ = fmt.print(sys.stdout, "failed: ")
            _ = show(sys.stdout, err, d)
            _ = io.write_str(sys.stdout, "\n")
        }
    }
    n, err := parse_uint("77")              // N results: no detail asked for
    _ = fmt.print(sys.stdout, "% %\n", n, err)
    return 0
}
