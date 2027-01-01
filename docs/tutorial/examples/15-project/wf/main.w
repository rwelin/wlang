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
        n := str.parse_int(args[1], 10) else { return _, Usage }
        if n < 0 { return _, Usage }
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
    text := str.from_bytes(a, data) else err, d { return err, .text(d) }
    defer str.free(a, text)
    return words.add_text(c, text)
}

// Counts the words of the file path, which it reads through f.
count_file :: fn(c: *words.Counter, f: *fs.Fs, a: *Allocator, path: string) -> Error(Detail) {
    data := fs.read_all(f, a, path) else err, d { return err, .read(d) }
    defer mem.free_slice(a, data)
    return count_bytes(c, a, data)
}

// Counts the words of everything r delivers, up to MAX_INPUT bytes.
count_stream :: fn(c: *words.Counter, r: *io.Reader, a: *Allocator) -> Error(Detail) {
    data := io.read_all(r, a, MAX_INPUT) else err { return err }
    defer mem.free_slice(a, data)
    return count_bytes(c, a, data)
}

// Writes "wf: ", then the failure, as one line.
report :: fn(w: *io.Writer, err: Error, name: string, d: Detail) {
    _ = io.write_str(w, "wf: ")
    _ = show(w, err, name, d)
    _ = io.write_str(w, "\n")
}

main :: fn(sys: *System) -> int {
    opts := parse_args(sys.args[1..]) else err {
        _ = fmt.print(sys.stderr, "%\n", error_message(err))
        return 2
    }
    c := words.counter(sys.alloc)
    defer words.release(&c)
    status := 0
    if len(opts.files) == 0 {
        count_stream(&c, sys.stdin, sys.alloc) else err, d {
            report(sys.stderr, err, "-", d)
            return 1
        }
    }
    for path in opts.files {
        count_file(&c, sys.fs, sys.alloc, path) else err, d {
            report(sys.stderr, err, path, d)
            status = 1
            continue
        }
    }
    top := words.top(&c, sys.alloc, opts.top) else err {
        report(sys.stderr, err, "-", .other)
        return 1
    }
    defer mem.free_slice(sys.alloc, top)
    for e in top {
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(4, e.count), e.word)
    }
    _ = fmt.print(sys.stdout, "(% words)\n", words.total(&c))
    return status
}
