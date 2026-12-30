// std/sort: sorting and binary search of slices. The order is a
// compile-time parameter, `$less: fn(a: T, b: T) -> bool` (a strict weak
// order: `less(a, b)` is "a goes before b"), so each comparison is a
// direct call. `less_int`, `less_string` and `less_f64` are ready-made
// orders; a function literal makes any other:
// `sort.sort(people, fn(a: Person, b: Person) -> bool { return a.age < b.age })`.
//
// Nothing here allocates or fails.

// Sorts xs in place by less; elements that are neither less than the
// other may end up in any order (use `sort_stable` to keep their order).
//
// Introsort: quicksort with median-of-three pivots, insertion sort below
// 16 elements, heapsort where the recursion gets deeper than 2 log2 n.
// Cost: O(n log n) comparisons in the worst case, no allocation;
// instantiates 6 small functions per (T, less).
pub sort :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) {
    depth := 0
    n := len(xs)
    while n > 1 {
        depth += 2
        n >>= 1
    }
    quick(xs, 0, len(xs), depth, less)
}

quick :: fn(xs: []$T, lo: int, hi: int, depth: int, $less: fn(a: T, b: T) -> bool) {
    a := lo
    b := hi
    d := depth
    while b - a > 16 {
        if d == 0 {
            heap_sort(xs, a, b, less)
            return
        }
        d -= 1
        // median of three to xs[a], then Hoare partition around it
        m := a + (b - a) / 2
        if less(xs[m], xs[a]) { swap(xs, m, a) }
        if less(xs[b - 1], xs[m]) {
            swap(xs, b - 1, m)
            if less(xs[m], xs[a]) { swap(xs, m, a) }
        }
        swap(xs, a, m)
        p := xs[a]
        i := a
        j := b
        while true {
            i += 1
            while less(xs[i], p) { i += 1 }
            j -= 1
            while less(p, xs[j]) { j -= 1 }
            if i >= j { break }
            swap(xs, i, j)
        }
        swap(xs, a, j)
        // recurse into the smaller side, loop on the larger
        if j - a < b - j - 1 {
            quick(xs, a, j, d, less)
            a = j + 1
        } else {
            quick(xs, j + 1, b, d, less)
            b = j
        }
    }
    insertion(xs, a, b, less)
}

swap :: fn(xs: []$T, i: int, j: int) {
    t := xs[i]
    xs[i] = xs[j]
    xs[j] = t
}

insertion :: fn(xs: []$T, lo: int, hi: int, $less: fn(a: T, b: T) -> bool) {
    for i in lo + 1..hi {
        v := xs[i]
        j := i
        while j > lo && less(v, xs[j - 1]) {
            xs[j] = xs[j - 1]
            j -= 1
        }
        xs[j] = v
    }
}

heap_sort :: fn(xs: []$T, lo: int, hi: int, $less: fn(a: T, b: T) -> bool) {
    n := hi - lo
    i := n / 2 - 1
    while i >= 0 {
        sift(xs, lo, i, n, less)
        i -= 1
    }
    k := n - 1
    while k > 0 {
        swap(xs, lo, lo + k)
        sift(xs, lo, 0, k, less)
        k -= 1
    }
}

// Moves the element at heap index i of xs[lo..lo+n] down to its place in
// the max-heap.
sift :: fn(xs: []$T, lo: int, i: int, n: int, $less: fn(a: T, b: T) -> bool) {
    r := i
    while true {
        c := 2 * r + 1
        if c >= n { return }
        if c + 1 < n && less(xs[lo + c], xs[lo + c + 1]) { c += 1 }
        if !less(xs[lo + r], xs[lo + c]) { return }
        swap(xs, lo + r, lo + c)
        r = c
    }
}

// Sorts xs in place by less, keeping elements that are neither less than
// the other in their order.
//
// Insertion sort of blocks of 20, then in-place merges by rotation (the
// SymMerge algorithm of Kim and Kutzner), so it needs no allocation.
// Cost: O(n log n) comparisons and O(n log² n) moves; instantiates 6
// small functions per (T, less).
pub sort_stable :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) {
    n := len(xs)
    block := 20
    a := 0
    while a < n {
        insertion(xs, a, min(a + block, n), less)
        a += block
    }
    while block < n {
        a = 0
        while a + block < n {
            sym_merge(xs, a, a + block, min(a + 2 * block, n), less)
            a += 2 * block
        }
        block *= 2
    }
}

// Merges the sorted runs xs[a..m] and xs[m..b] in place, stably.
sym_merge :: fn(xs: []$T, a: int, m: int, b: int, $less: fn(a: T, b: T) -> bool) {
    if m - a == 0 || b - m == 0 { return }
    if m - a == 1 {
        // insert xs[a] into xs[m..b]
        i := m
        j := b
        while i < j {
            h := i + (j - i) / 2
            if less(xs[h], xs[a]) { i = h + 1 } else { j = h }
        }
        for k in a..i - 1 { swap(xs, k, k + 1) }
        return
    }
    if b - m == 1 {
        // insert xs[m] into xs[a..m]
        i := a
        j := m
        while i < j {
            h := i + (j - i) / 2
            if !less(xs[m], xs[h]) { i = h + 1 } else { j = h }
        }
        k := m
        while k > i {
            swap(xs, k, k - 1)
            k -= 1
        }
        return
    }
    mid := a + (b - a) / 2
    n := mid + m
    start := 0
    r := 0
    if m > mid {
        start = n - b
        r = mid
    } else {
        start = a
        r = m
    }
    p := n - 1
    while start < r {
        c := start + (r - start) / 2
        if !less(xs[p - c], xs[c]) { start = c + 1 } else { r = c }
    }
    end := n - start
    if start < m && m < end { rotate(xs, start, m, end) }
    if a < start && start < mid { sym_merge(xs, a, start, mid, less) }
    if mid < end && end < b { sym_merge(xs, mid, end, b, less) }
}

// Exchanges the blocks xs[a..m] and xs[m..b] (by three reversals).
rotate :: fn(xs: []$T, a: int, m: int, b: int) {
    reverse(xs, a, m)
    reverse(xs, m, b)
    reverse(xs, a, b)
}

reverse :: fn(xs: []$T, a: int, b: int) {
    i := a
    j := b - 1
    while i < j {
        swap(xs, i, j)
        i += 1
        j -= 1
    }
}

// Reports whether xs is sorted by less (no element is less than the one
// before it).
//
// Pure.
pub is_sorted :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) -> bool {
    for i in 1..len(xs) {
        if less(xs[i], xs[i - 1]) { return false }
    }
    return true
}

// Returns the first index i of the sorted xs with !less(xs[i], x): where x
// would be inserted before its equals.
//
// Cost: O(log n). Pure.
pub lower_bound :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> int
    requires audit is_sorted(xs, less)
{
    i := 0
    j := len(xs)
    while i < j {
        h := i + (j - i) / 2
        if less(xs[h], x) { i = h + 1 } else { j = h }
    }
    return i
}

// Returns the first index i of the sorted xs with less(x, xs[i]): where x
// would be inserted after its equals.
//
// Cost: O(log n). Pure.
pub upper_bound :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> int
    requires audit is_sorted(xs, less)
{
    i := 0
    j := len(xs)
    while i < j {
        h := i + (j - i) / 2
        if !less(x, xs[h]) { i = h + 1 } else { j = h }
    }
    return i
}

// Returns the index of an element of the sorted xs equal to x (neither is
// less than the other), the first such one, or none.
//
// Cost: O(log n). Pure.
pub search :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> ?int
    requires audit is_sorted(xs, less)
{
    i := lower_bound(xs, x, less)
    if i < len(xs) && !less(x, xs[i]) { return i }
    return none
}

// Reports whether a < b: the order of ints.
//
// Pure.
pub less_int :: fn(a: int, b: int) -> bool { return a < b }

// Reports whether a goes before b byte by byte (as `str.compare(a, b) <
// 0`): for UTF-8, the order of code points.
//
// Pure.
pub less_string :: fn(a: string, b: string) -> bool {
    n := min(len(a), len(b))
    for i in 0..n {
        if a[i] != b[i] { return a[i] < b[i] }
    }
    return len(a) < len(b)
}

// Reports whether a goes before b in the total order of IEEE 754: -NaN
// first, then -inf … -0.0, 0.0 … inf, then NaN; so a slice with NaNs
// sorts too.
//
// Pure.
pub less_f64 :: fn(a: f64, b: f64) -> bool {
    return key_f64(a) < key_f64(b)
}

// The bits of x as an i64 that orders as the total order.
key_f64 :: fn(x: f64) -> i64 {
    k := bitcast(i64, x)
    if k < 0 { return k ^ 0x7FFF_FFFF_FFFF_FFFF }
    return k
}
