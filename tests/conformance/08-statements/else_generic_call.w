// rules: stmt.else.error
// kind: run
// An else clause after a call of a generic error function, in all three
// forms: a call statement, a define and an assignment (with the detail).
fmt :: import "std/fmt"

Big :: error "too big"
At :: struct { n: int }

limit :: fn(x: $T, max: T) -> Error {
    if x > max { return Big }
    return ok
}

halve :: fn(x: $T) -> (T, Error(At)) {
    if x > 100 { return _, Big, At.{ n = cast(int, x) } }
    return x / 2, ok
}

run :: fn(sys: *System, n: int) -> Error {
    w := sys.stdout
    limit(n, 50) else err {
        _ = fmt.print(w, "limit(%): %\n", n, error_name(err))
        return err
    }
    limit(cast(u8, n), 40) else { return Big }
    h := halve(n) else { return Big }
    h = halve(h * 10) else err, d {
        _ = fmt.print(w, "halve: % at %\n", error_name(err), d.n)
        return err
    }
    _ = fmt.print(w, "%: %\n", n, h)
    return ok
}

main :: fn(sys: *System) -> int {
    _ = run(sys, 4)
    _ = run(sys, 45)
    _ = run(sys, 60)
    _ = run(sys, 30)
    return 0
}
