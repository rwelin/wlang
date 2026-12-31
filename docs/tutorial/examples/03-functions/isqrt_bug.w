fmt :: import "std/fmt"

isqrt :: fn(n: int) -> (r: int)
    requires n >= 0
    ensures  r * r <= n && (r + 1) * (r + 1) > n
{
    lo, hi := 0, n
    while hi - lo > 1 {
        mid := lo + (hi - lo) / 2
        if mid * mid <= n {
            lo = mid
        } else {
            hi = mid
        }
    }
    return lo
}

main :: fn(sys: *System) -> int {
    for n in 0..10 {
        _ = fmt.print(sys.stdout, "isqrt(%) = %\n", n, isqrt(n))
    }
    return 0
}
