// rules: conf.impl.accept
// kind: run
// example: 22_3.w
diag :: import "std/diag"

pub BadLine :: error "malformed key=value line"

// Counts "key=value" lines. The first bad line is reported through d.
pub count_pairs :: fn(path: string, text: string, d: *diag.Sink) -> (pairs: int, err: Error)
    ensures pairs >= 0
{
    count := 0
    line := 1
    seen_eq := false
    empty := true
    for c in text {
        if c == '\n' {
            if !empty && !seen_eq {
                diag.report(d, BadLine, diag.Loc.{ file = path, line = line, col = 1 }, "expected '='")
                return _, BadLine
            }
            if seen_eq { count += 1 }
            line += 1
            seen_eq = false
            empty = true
        } else {
            empty = false
            if c == '=' { seen_eq = true }
        }
    }
    if !empty {
        if !seen_eq {
            diag.report(d, BadLine, diag.Loc.{ file = path, line = line, col = 1 }, "expected '='")
            return _, BadLine
        }
        count += 1
    }
    return count, ok
}

fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    sink := diag.writer_sink(sys.stderr)
    n, err := count_pairs("good.txt", "a=1\nb=2\n\nc=3", &sink)
    _ = fmt.print(sys.stdout, "% %\n", n, err)
    n, err = count_pairs("bad.txt", "a=1\noops\n", &sink)
    _ = fmt.print(sys.stdout, "%\n", err)
    return 0
}
