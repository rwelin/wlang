// rules: std.errors.trace err.trace.read
// kind: run
// write_trace writes one line per entry, `while handling:` after each
// `during` entry that is not the last and `… earlier entries lost` when
// entries were lost; log.trace writes its header line and those lines,
// and both write nothing with nothing held. The text of an entry line is
// implementation-defined, so only the lines' shape is printed.
errors :: import "std/errors"
fmt :: import "std/fmt"
log :: import "std/log"
str :: import "std/str"

Missing :: error "missing"
Deep :: error "deep"
Other :: error "other"
find :: fn() -> Error { return Missing }
deep :: fn(n: int) -> Error {
    if n == 0 { return Deep }
    return deep(n - 1)
}

// the lines of s with each entry line as `E`
shape :: fn(w: *fmt.Writer, s: string) {
    start := 0
    for i in 0..len(s) {
        if s[i] == '\n' {
            ln := s[start..i]
            if str.starts_with(ln, "    ") && ln != "    while handling:" && !str.starts_with(ln, "    …") {
                _ = fmt.print(w, "E\n")
            } else {
                _ = fmt.print(w, "%\n", ln)
            }
            start = i + 1
        }
    }
    _ = fmt.print(w, "--\n")
}

written :: fn(sys: *System) {
    b := str.builder(sys.alloc)
    bw := str.builder_writer(&b)
    _ = errors.write_trace(&bw)
    lg := log.logger(&bw, .debug)
    log.trace(&lg, .info)
    shape(sys.stdout, str.finish(&b))
}

main :: fn(sys: *System) -> int {
    written(sys)                        // nothing held: nothing
    e := find()
    if e != ok {
        written(sys)                    // one entry
        e2 := deep(2)
        if e2 != ok { written(sys) }    // three during entries, then the handled one
    }
    e3 := deep(40)
    if e3 != ok { written(sys) }        // 32 entries, earlier ones lost
    return 0
}
