// rules: stmt.else.return err.detail.forward
// kind: run
// `else return` on :=, = and a call statement: on ok the results are
// stored and the function goes on; otherwise it returns `_` for its other
// results and the call's error. The detail is the call's when the detail
// types are identical and the zero value when either is NoDetail; defers
// run.
fmt :: import "std/fmt"
io  :: import "std/io"

Neg :: error "negative"
Big :: error "too big"
Where :: struct { at: int }

half :: fn(n: int) -> (int, Error(Where)) {
    if n < 0 { return _, Neg, Where.{ at = n } }
    if n > 100 { return _, Big }
    return n / 2, ok
}

pair :: fn(n: int) -> (int, int, Error) {
    if n < 0 { return _, _, Neg }
    return n, n + 1, ok
}

check :: fn(n: int) -> Error {
    if n > 10 { return Big }
    return ok
}

// identical detail types: the detail is forwarded
quarter :: fn(w: *io.Writer, n: int) -> (int, Error(Where)) {
    defer _ = io.write_str(w, "[quarter left] ")
    h := half(n) else return
    q := 0
    q = half(h) else return
    return q, ok
}

// several results, a NoDetail callee: the detail is the zero value
sum3 :: fn(n: int) -> (int, string, Error(Where)) {
    a, b := pair(n) else return
    check(b) else return
    return a + b, "sum", ok
}

// a detailed callee in a NoDetail function
plain :: fn(n: int) -> Error {
    _ = half(n) else return
    return ok
}

show :: fn(w: *io.Writer, n: int) -> Error {
    q, e, d := quarter(w, n)
    fmt.print(w, "quarter(%): % % %\n", n, q, error_name(e), d.at) else return
    s, t, e2, d2 := sum3(n)
    fmt.print(w, "sum3(%): % % % %\n", n, s, t, error_name(e2), d2.at) else return
    fmt.print(w, "plain(%): %\n", n, error_name(plain(n))) else return
    return ok
}

main :: fn(sys: *System) -> int {
    for n in [_]int.{ 12, 8, -3, 300 } {
        _ = show(sys.stdout, n)
    }
    return 0
}
