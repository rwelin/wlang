fmt :: import "std/fmt"
io  :: import "std/io"

pub BadLine :: error "malformed key=value line"

// Where count_pairs failed.
pub LineDetail :: struct {
    pub line: int
    pub col:  int
}

// Counts "key=value" lines; the detail of BadLine is the first bad line.
pub count_pairs :: fn(text: string) -> (pairs: int, err: Error(LineDetail))
    ensures pairs >= 0
{
    count := 0
    line := 1
    seen_eq := false
    empty := true
    for c in text {
        if c == '\n' {
            if !empty && !seen_eq {
                return _, BadLine, LineDetail.{ line = line, col = 1 }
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
            return _, BadLine, LineDetail.{ line = line, col = 1 }
        }
        count += 1
    }
    return count, ok
}

// "LINE:COL: MSG", for callers that print the failure.
pub show :: fn(w: *io.Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "%:%: %", d.line, d.col, error_message(err))
}
