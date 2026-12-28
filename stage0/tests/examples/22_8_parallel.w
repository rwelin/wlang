// spec 22.8 Parallel loops and reductions [later] (extracted verbatim)
thread :: import "std/thread"

pub dot :: fn(pool: *thread.Pool, a: []f64, b: []f64) -> f64
    requires len(a) == len(b)
{
    total: f64 = 0
    parallel(pool) for i in 0..len(a) reduce(+) total {
        total += a[i] * b[i]         // a, b are read in place
    }
    return total                     // deterministic: chunked, combined in order
}

pub scale :: fn(pool: *thread.Pool, out: []f64, xs: []f64, k: f64)
    requires len(out) == len(xs)
{
    parallel(pool) for i in 0..len(xs) {
        out[i] = xs[i] * k           // own-slot write; f64 is tear-free
    }
}
