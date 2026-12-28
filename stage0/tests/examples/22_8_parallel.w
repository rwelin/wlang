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
        out[i] = xs[i] * k           // own-slot write
    }
}

pub Parsed :: struct { pub tree: ?*Tree; pub err: Error }

// Each iteration allocates its tree in its worker's arena; the trees live in
// scratch until the caller resets it.
pub parse_all :: fn(pool: *thread.Pool, scratch: *thread.Scratch, texts: []string, out: []Parsed)
    requires len(out) == len(texts)
{
    parallel(pool) for i in 0..len(texts) worker(w, scratch) {
        tree, err := parse(w.alloc, texts[i])    // strings are immutable: usable freely
        if err == ok {
            out[i] = Parsed.{ tree = tree, err = ok }
        } else {
            out[i] = Parsed.{ err = err }
        }
    }
}

// Task block: the two halves are exclusive, disjoint []int ranges.
pub sort_parallel :: fn(pool: *thread.Pool, xs: []int) {
    mid := len(xs) / 2
    lo := xs[..mid]
    hi := xs[mid..]
    parallel(pool) {
        sort(lo)
        sort(hi)
    }
    merge_halves(xs, mid)
}
