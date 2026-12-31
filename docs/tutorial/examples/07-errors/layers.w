fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

pub Empty     :: error "empty number"
pub BadDigit  :: error "not a decimal digit"
pub NoComma   :: error "expected x,y"

pub NumberDetail :: struct { pub offset: int }

parse_uint :: fn(s: string) -> (int, Error(NumberDetail)) {
    if len(s) == 0 { return _, Empty }
    n := 0
    for c, i in s {
        if c < '0' || c > '9' { return _, BadDigit, .{ offset = i } }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

Point :: struct { x: int; y: int }

// The detail of parse_point: which part failed, with that part's detail.
pub PointDetail :: union {
    no_comma
    x: NumberDetail
    y: NumberDetail
}

parse_point :: fn(s: string) -> (Point, Error(PointDetail)) {
    comma := 0
    if at := str.find(s, ",") {
        comma = at
    } else {
        return _, NoComma, .no_comma
    }
    x, err, d := parse_uint(s[..comma])
    if err != ok { return _, err, .x(d) }           // the same code, a wrapped detail
    y, err2, d2 := parse_uint(s[comma + 1..])
    if err2 != ok { return _, err2, .y(d2) }
    return .{ x = x, y = y }, ok
}

show :: fn(w: *io.Writer, err: Error, d: PointDetail) -> Error {
    switch d {
    case .no_comma: return io.write_str(w, error_message(err))
    case .x(n): return show_part(w, "x", err, n)
    case .y(n): return show_part(w, "y", err, n)
    }
}

show_part :: fn(w: *io.Writer, part: string, err: Error, d: NumberDetail) -> Error {
    if err == BadDigit {
        return fmt.print(w, "%, byte %: %", part, d.offset, error_message(err))
    }
    return fmt.print(w, "%: %", part, error_message(err))
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "3,4", "34", "3,", "3,4x", "a,4" }
    for s in inputs {
        p, err, d := parse_point(s)
        switch err {
        case ok:
            _ = fmt.print(sys.stdout, "%: (%, %)\n", s, p.x, p.y)
        case BadDigit:                              // callers can still switch on the code
            _ = fmt.print(sys.stdout, "%: a typo? ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
        else:
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
        }
    }
    return 0
}
