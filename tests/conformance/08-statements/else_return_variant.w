// rules: stmt.else.return_variant stmt.else.return
// kind: run
// `else return .v` returns the call's error with the detail .v(d); for a
// NoDetail call, v may be payloadless and the detail is .v. On ok the
// statement stores and the function goes on.
fmt :: import "std/fmt"

Neg :: error "negative"
Full :: error "full"
Where :: struct { at: int }

half :: fn(n: int) -> (int, Error(Where)) {
    if n < 0 { return _, Neg, Where.{ at = n } }
    return n / 2, ok
}

room :: fn(n: int) -> Error {
    if n > 50 { return Full }
    return ok
}

Step :: union {
    no_detail
    halving: Where
    space
}

run :: fn(n: int) -> (int, string, Error(Step)) {
    h := half(n) else return .halving
    room(h) else return .space
    x, y := 0, ""
    x, y = label(h) else return .halving
    return x, y, ok
}

label :: fn(n: int) -> (int, string, Error(Where)) {
    if n == 7 { return _, _, Neg, Where.{ at = 700 } }
    return n, "half", ok
}

main :: fn(sys: *System) -> int {
    for n in [_]int.{ 8, -5, 200, 14 } {
        x, s, err, d := run(n)
        _ = fmt.print(sys.stdout, "%: % '%' % ", n, x, s, error_name(err))
        switch d {
        case .no_detail: _ = fmt.print(sys.stdout, "none\n")
        case .halving(w): _ = fmt.print(sys.stdout, "halving %\n", w.at)
        case .space: _ = fmt.print(sys.stdout, "space\n")
        }
    }
    return 0
}
