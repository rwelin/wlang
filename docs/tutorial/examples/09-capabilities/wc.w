fmt :: import "std/fmt"
fs  :: import "std/fs"
io  :: import "std/io"
mem :: import "std/mem"

Counts :: struct {
    lines:   int
    words:   int
    bytes:   int
    in_word: bool
}

// Counts data, which may be one piece of a longer stream.
add :: fn(c: *Counts, data: []u8) {
    for b in data {
        c.bytes += 1
        if b == '\n' {
            c.lines += 1
        }
        space := b == ' ' || b == '\n' || b == '\t'
        if !space && !c.in_word {
            c.words += 1
        }
        c.in_word = !space
    }
}

// Reads r to its end. All this function can do is read from r.
count_stream :: fn(r: *io.Reader) -> (Counts, Error) {
    c := Counts.{}
    buf : [4096]u8
    while true {
        n, err := io.read(r, buf[..])
        if err != ok {
            return _, err
        }
        if n == 0 {
            return c, ok
        }
        add(&c, buf[..n])
    }
}

report :: fn(w: *io.Writer, c: Counts, name: string) {
    _ = fmt.print(w, "% % % %\n", c.lines, c.words, c.bytes, name)
}

main :: fn(sys: *System) -> int {
    if len(sys.args) == 1 {
        c, err := count_stream(sys.stdin)
        if err != ok {
            _ = fmt.print(sys.stderr, "wc: %\n", error_message(err))
            return 1
        }
        report(sys.stdout, c, "-")
        return 0
    }
    status := 0
    for path in sys.args[1..] {
        data, err, d := fs.read_all(sys.fs, sys.alloc, path)
        if err != ok {
            _ = io.write_str(sys.stderr, "wc: ")
            _ = fs.show(sys.stderr, err, d)
            _ = io.write_str(sys.stderr, "\n")
            status = 1
            continue
        }
        defer mem.free_slice(sys.alloc, data)
        c := Counts.{}
        add(&c, data)
        report(sys.stdout, c, path)
    }
    return status
}
