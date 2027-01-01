// rules: conf.impl.accept err.detail.bind err.detail.value stmt.else.return_variant
// kind: run
// example: 22_12.w
// args: good.ini missing.ini bad.ini
fmt :: import "std/fmt"
fs  :: import "std/fs"
io  :: import "std/io"
mem :: import "std/mem"
str :: import "std/str"

pub BadLine :: error "malformed key=value line"

// The detail of load: the step that failed, with that step's own detail.
pub LoadDetail :: union {
    read:  fs.Detail
    utf8:  str.Detail
    parse: int              // the line
}

// The number of key=value lines of text; BadLine's detail is the line.
parse :: fn(text: string) -> (int, Error(int)) {
    count := 0
    line := 1
    seen_eq := false
    empty := true
    for c in text {
        if c == '\n' {
            if !empty && !seen_eq { return _, BadLine, line }
            if seen_eq { count += 1 }
            line += 1
            seen_eq = false
            empty = true
        } else {
            empty = false
            if c == '=' { seen_eq = true }
        }
    }
    if !empty && !seen_eq { return _, BadLine, line }
    if seen_eq { count += 1 }
    return count, ok
}

// Each step that fails passes its error up, with its detail wrapped in
// the step's variant of LoadDetail (stmt.else.return_variant).
pub load :: fn(sys: *System, path: string) -> (pairs: int, err: Error(LoadDetail)) {
    data := fs.read_all(sys.fs, sys.alloc, path) else return .read
    defer mem.free_slice(sys.alloc, data)
    text := ""
    unsafe { text = str.view_bytes(data) else return .utf8 }
    n := parse(text) else return .parse
    return n, ok
}

pub show :: fn(w: *io.Writer, err: Error, d: LoadDetail) -> Error {
    switch d {
    case .read(r): return fs.show(w, err, r)
    case .utf8(u): return fmt.print(w, "byte %: %", u.offset, error_message(err))
    case .parse(line): return fmt.print(w, "line %: %", line, error_message(err))
    }
}

main :: fn(sys: *System) -> int {
    status := 0
    for path in sys.args[1..] {
        n, err, d := load(sys, path)
        if err != ok {
            _ = fmt.print(sys.stderr, "config %: ", path)
            _ = show(sys.stderr, err, d)
            _ = io.write_str(sys.stderr, "\n")
            status = 1
            continue
        }
        _ = fmt.print(sys.stdout, "%: % pairs\n", path, n)
    }
    return status
}
