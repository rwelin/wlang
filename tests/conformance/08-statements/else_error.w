// rules: stmt.else.error stmt.else.scope stmt.else.must_use stmt.else.order err.detail.bind
// kind: run
// An else clause on :=, = and a call statement: on ok the results are
// stored; on an error nothing is stored and the block runs with the error
// and the detail bound.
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

run :: fn(w: *io.Writer, n: int) -> Error {
    h := half(n) else err, d {
        _ = fmt.print(w, "half(%): % at %\n", n, error_name(err), d.at)
        return err
    }
    check(h) else err {
        _ = fmt.print(w, "check(%): %\n", h, error_name(err))
        return err
    }
    a, b := pair(h) else { return Neg }
    // a failing assignment stores nothing
    kept := 7
    for i in 0..2 {
        kept = half(i * 300 + 10) else { break }
    }
    _ = fmt.print(w, "% % % %\n", h, a, b, kept)
    return ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = run(w, 8)
    _ = run(w, -3)
    _ = run(w, 200)
    _ = run(w, 40)
    // the same names in sibling clauses; the detail is optional
    for n in 0..4 {
        x := half(n * 60) else err { _ = fmt.print(w, "% skipped (%)\n", n, error_name(err)); continue }
        y := half(x) else err { _ = fmt.print(w, "%\n", error_name(err)); continue }
        _ = fmt.print(w, "% %\n", x, y)
    }
    return 0
}
