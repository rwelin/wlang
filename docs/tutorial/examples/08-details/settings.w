fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

NoEquals :: error "expected name = value"

// The detail of parse_settings: the line, and for a bad number str's
// detail, with the offset in the line.
Detail :: struct {
    line:   int
    number: str.Detail
}

// The sum of the values of lines "name = number".
parse_settings :: fn(text: string) -> (int, Error(Detail)) {
    total := 0
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.trim(line) == "" { continue }
        eq := str.find(line, "=") else { return _, NoEquals, .{ line = n } }
        value := str.trim(line[eq + 1..])
        start := eq + 1 + unwrap(str.find(line[eq + 1..], value))   // value's offset in line
        v := str.parse_int(value, 10) else err, d {
            // str's detail has the offset in value: make it one in line
            return _, err, .{ line = n, number = .{ offset = start + d.offset, expected = d.expected } }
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
        total := parse_settings(text) else err, d {
            _ = show(sys.stdout, err, d)
            _ = io.write_str(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "total %\n", total)
    }
    return 0
}
