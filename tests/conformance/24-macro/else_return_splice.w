// rules: macro.splice.category stmt.else.return stmt.else.return_variant
// kind: run
// Quoted statements with `else return` and `else return .v`, the variant
// written in the quote and unquoted, are spliced by statement macros: the
// variant name is looked up in the detail type, not hygienically renamed.
fmt :: import "std/fmt"
io  :: import "std/io"

Bad :: error "bad"
Step :: union { no_detail; first: int; second: int }

f :: fn(a: int) -> (int, Error(int)) {
    if a > 2 { return _, Bad, a * 100 }
    return a * 10, ok
}

// x := f(n), wrapping the detail in .first on failure
first :: fn(x: code, n: code) -> code {
    return #quote { $(x) := f($(n)) else return .first }
}

// x := f(n), wrapping the detail in variant v on failure
wrap :: fn(x: code, n: code, v: code) -> code {
    return #quote { $(x) := f($(n)) else return .$(v) }
}

run :: fn(a: int, b: int) -> (int, Error(Step)) {
    @first(p, a)
    @wrap(q, b, second)
    return p + q, ok
}

plain :: fn(x: code, n: code) -> code {
    return #quote { $(x) := f($(n)) else return }
}

run2 :: fn(a: int) -> (int, Error(int)) {
    @plain(p, a)
    return p, ok
}

show :: fn(w: *io.Writer, a: int, b: int) {
    _, err, d := run(a, b)
    switch d {
    case .no_detail: _ = fmt.print(w, "% none\n", error_name(err))
    case .first(n): _ = fmt.print(w, "% first %\n", error_name(err), n)
    case .second(n): _ = fmt.print(w, "% second %\n", error_name(err), n)
    }
}

main :: fn(sys: *System) -> int {
    show(sys.stdout, 1, 2)
    show(sys.stdout, 5, 2)
    show(sys.stdout, 1, 7)
    _, e, d := run2(9)
    _ = fmt.print(sys.stdout, "% %\n", error_name(e), d)
    return 0
}
