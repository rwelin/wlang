// The tests of std/sort.

// A small deterministic generator (xorshift64).
next :: fn(s: *u64) -> u64 {
    x := s.*
    x ^= x << 13
    x ^= x >> 7
    x ^= x << 17
    s.* = x
    return x
}

Pair :: struct { key: int; seq: int }
less_key :: fn(a: Pair, b: Pair) -> bool { return a.key < b.key }

// Fills xs by pattern p with keys below k.
fill :: fn(xs: []int, p: int, k: int, s: *u64) {
    n := len(xs)
    for i in 0..n {
        switch p {
        case 0: xs[i] = cast(int, next(s) % cast(u64, k))
        case 1: xs[i] = i
        case 2: xs[i] = n - i
        case 3: xs[i] = 7
        else: xs[i] = min(i, n - i)        // organ pipe
        }
    }
}

test "sort and sort_stable sort every pattern and size" {
    s: u64 = 88172645463325252
    buf: [600]int
    sums := 0
    for n in 0..120 {
        for p in 0..5 {
            for stable in 0..2 {
                xs := buf[..n * 5]
                fill(xs, p, 50, &s)
                sum := 0
                for x in xs { sum += x }
                if stable == 1 { sort_stable(xs, less_int) } else { sort(xs, less_int) }
                assert(is_sorted(xs, less_int))
                after := 0
                for x in xs { after += x }
                assert(sum == after)
                sums += sum
            }
        }
    }
    assert(sums > 0)
}

test "heapsort, the fallback" {
    s: u64 = 1
    buf: [300]int
    fill(buf[..], 0, 1000, &s)
    heap_sort(buf[..], 10, 290, less_int)
    assert(is_sorted(buf[10..290], less_int))
}

test "sort_stable keeps the order of equals" {
    s: u64 = 42
    ps: [500]Pair
    for i in 0..len(ps) { ps[i] = Pair.{ key = cast(int, next(&s) % 10), seq = i } }
    sort_stable(ps[..], less_key)
    for i in 1..len(ps) {
        assert(ps[i - 1].key < ps[i].key || (ps[i - 1].key == ps[i].key && ps[i - 1].seq < ps[i].seq))
    }
}

test "binary search" {
    xs := [7]int.{ 1, 3, 3, 3, 5, 8, 13 }
    assert(lower_bound(xs[..], 3, less_int) == 1 && upper_bound(xs[..], 3, less_int) == 4)
    assert(lower_bound(xs[..], 0, less_int) == 0 && upper_bound(xs[..], 13, less_int) == 7)
    assert(lower_bound(xs[..], 6, less_int) == 5)
    assert(unwrap(search(xs[..], 3, less_int)) == 1 && search(xs[..], 4, less_int) == none)
    assert(search(xs[..0], 4, less_int) == none)
}

test "ready-made orders" {
    names := [5]string.{ "pear", "apple", "fig", "", "apples" }
    sort(names[..], less_string)
    assert(names[0] == "" && names[1] == "apple" && names[2] == "apples" && names[4] == "pear")
    nan := 0.0 / 0.0
    fs := [6]f64.{ 1.0, nan, -0.0, 0.0, -1.0 / 0.0, -nan }
    sort(fs[..], less_f64)
    assert(fs[0] != fs[0] && fs[1] == -1.0 / 0.0 && bitcast(u64, fs[2]) == bitcast(u64, -0.0))
    assert(bitcast(u64, fs[3]) == 0 && fs[4] == 1.0 && fs[5] != fs[5])
}
