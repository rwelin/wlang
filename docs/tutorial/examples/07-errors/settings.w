fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

pub NoEquals :: error "expected name = value"

// The detail of parse_settings: the line, and str's detail for a bad number.
pub Detail :: struct {
    pub line:   int
    pub number: str.Detail
}

// The sum of the values of lines "name = number".
parse_settings :: fn(text: string) -> (int, Error(Detail)) {
    total := 0
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.trim(line) == "" { continue }
        _, value, found := str.cut(line, "=")
        if !found {
            return _, NoEquals, .{ line = n }
        }
        v, err, d := str.parse_int(str.trim(value), 10)
        if err != ok {
            return _, err, .{ line = n, number = d }
        }
        total += v
    }
    return total, ok
}

show :: fn(w: *io.Writer, err: Error, d: Detail) -> Error {
    e := fmt.print(w, "line %: ", d.line)
    if e != ok { return e }
    if err == NoEquals { return io.write_str(w, error_message(err)) }
    return str.show(w, err, d.number)
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "width = 80\nheight = 24\n", "width = 80\n\nheight: 24\n", "width = 8O\n" }
    for text in inputs {
        total, err, d := parse_settings(text)
        if err != ok {
            _ = show(sys.stdout, err, d)
            _ = io.write_str(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "total %\n", total)
    }
    return 0
}
