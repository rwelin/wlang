thread :: import "std/thread"

dot :: fn(pool: *thread.Pool, a: []f64, b: []f64) -> f64
    requires len(a) == len(b)
{
    total: f64 = 0
    parallel(pool) for i in 0..len(a) reduce(+) total {
        total += a[i] * b[i]
    }
    return total
}

main :: fn(sys: *System) -> int { return 0 }
