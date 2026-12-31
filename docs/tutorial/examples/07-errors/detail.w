fmt :: import "std/fmt"
io  :: import "std/io"

pub Empty    :: error "empty number"
pub BadDigit :: error "not a decimal digit"

// How parse_uint failed: where, and what it found there.
pub Detail :: struct {
    pub offset: int
    pub found:  rune
}

parse_uint :: fn(s: string) -> (int, Error(Detail)) {
    if len(s) == 0 {
        return _, Empty                        // no detail: it is zero
    }
    n := 0
    for c, i in s {
        if c < '0' || c > '9' {
            return _, BadDigit, Detail.{ offset = i, found = c }
        }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

// Writes a failure of parse_uint as one line, without a newline.
show :: fn(w: *io.Writer, err: Error, d: Detail) -> Error {
    if err != BadDigit {
        return io.write_str(w, error_message(err))
    }
    return fmt.print(w, "byte %: % ('%')", d.offset, error_message(err), d.found)
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "1234", "", "12x4" }
    for s in inputs {
        n, err, d := parse_uint(s)             // three results: the detail too
        if err != ok {
            _ = fmt.print(sys.stdout, "\"%\": ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "\"%\" is %\n", s, n)
    }
    n, err := parse_uint("77")                 // two results: no detail
    _ = fmt.print(sys.stdout, "% %\n", n, err)
    return 0
}
