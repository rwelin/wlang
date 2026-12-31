// wf: prints the most frequent words of its input.
//
//     wf [-n N] [FILE...]
//
// With no FILE, wf reads standard input.

fmt   :: import "std/fmt"
fs    :: import "std/fs"
io    :: import "std/io"
mem   :: import "std/mem"
str   :: import "std/str"
words :: import "words"

pub Usage :: error "usage: wf [-n N] [FILE...]"

MAX_INPUT :: 1 << 30        // bytes read from standard input at most

Options :: struct {
    top:   int
    files: []string
}

parse_args :: fn(args: []string) -> (Options, Error) {
    opts := Options.{ top = 10, files = args }
    if len(args) >= 1 && args[0] == "-n" {
        if len(args) < 2 { return _, Usage }
        n, err := str.parse_int(args[1], 10)
        if err != ok || n < 0 { return _, Usage }
        opts.top = n
        opts.files = args[2..]
    }
    return opts, ok
}

// Where counting failed: reading a file, decoding its text, or another
// step (the zero value).
pub Detail :: union {
    other
    read: fs.Detail
    text: str.Detail
}

show :: fn(w: *io.Writer, err: Error, name: string, d: Detail) -> Error {
    switch d {
    case .read(r): return fs.show(w, err, r)
    case .text(t):
        e := fmt.print(w, "%: ", name)
        if e != ok { return e }
        return str.show(w, err, t)
    case .other:   return fmt.print(w, "%: %", name, error_message(err))
    }
}

// Counts the words of data, which is named name.
count_bytes :: fn(c: *words.Counter, a: *Allocator, data: []u8) -> Error(Detail) {
    text, err, ud := str.from_bytes(a, data)
    if err != ok { return err, .text(ud) }
    defer str.free(a, text)
    return words.add_text(c, text)
}

count_file :: fn(c: *words.Counter, sys: *System, path: string) -> Error(Detail) {
    data, err, d := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok { return err, .read(d) }
    defer mem.free_slice(sys.alloc, data)
    return count_bytes(c, sys.alloc, data)
}

count_stdin :: fn(c: *words.Counter, sys: *System) -> Error(Detail) {
    data, err := io.read_all(sys.stdin, sys.alloc, MAX_INPUT)
    if err != ok { return err }
    defer mem.free_slice(sys.alloc, data)
    return count_bytes(c, sys.alloc, data)
}

main :: fn(sys: *System) -> int {
    opts, err := parse_args(sys.args[1..])
    if err != ok {
        _ = fmt.print(sys.stderr, "%\n", error_message(err))
        return 2
    }
    c := words.counter(sys.alloc)
    defer words.release(&c)
    status := 0
    if len(opts.files) == 0 {
        cerr, d := count_stdin(&c, sys)
        if cerr != ok {
            _ = show(sys.stderr, cerr, "-", d)
            _ = io.write_str(sys.stderr, "\n")
            return 1
        }
    }
    for path in opts.files {
        cerr, d := count_file(&c, sys, path)
        if cerr != ok {
            _ = io.write_str(sys.stderr, "wf: ")
            _ = show(sys.stderr, cerr, path, d)
            _ = io.write_str(sys.stderr, "\n")
            status = 1
        }
    }
    top, terr := words.top(&c, sys.alloc, opts.top)
    if terr != ok { return 1 }
    defer mem.free_slice(sys.alloc, top)
    for e in top {
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(4, e.count), e.word)
    }
    _ = fmt.print(sys.stdout, "(% words)\n", words.total(&c))
    return status
}
