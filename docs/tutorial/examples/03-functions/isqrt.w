fmt :: import "std/fmt"

// The integer square root: the largest r with r * r <= n.
isqrt :: fn(n: int) -> (r: int)
    requires n >= 0
    ensures  r * r <= n && (r + 1) * (r + 1) > n
{
    lo, hi := 0, n + 1          // r is in lo..hi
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
    _ = fmt.print(sys.stdout, "isqrt of 0..9:")
    for n in 0..10 {
        _ = fmt.print(sys.stdout, " %", isqrt(n))
    }
    _ = fmt.print(sys.stdout, "\nisqrt(1_000_000_007) = %\n", isqrt(1_000_000_007))
    return 0
}
