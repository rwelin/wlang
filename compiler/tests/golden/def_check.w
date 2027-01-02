// --def-check=report: the definition check of every generic, as one report
// line per error, with the pending sets; the exit status is that of the
// ordinary check (0 here). docs/plans/ct-functions.md, milestone M2a.

// an error that no binding of T removes (both pending sets are empty)
latent :: fn(x: $T) -> int {
    y: int = "one"
    return y
}

// an error in an expression pending on T
pending :: fn($T: type) -> int {
    K :: size_of(T)
    return K + "one"
}

// pending code that is never evaluated, and unknown types that absorb
quiet :: fn($N: int, xs: []$T) -> [N]T {
    a: [N]T
    b := a[N + 3]
    _ = xs[0].name + b
    return a
}

main :: fn(sys: *System) -> int { return 0 }
