fmt :: import "std/fmt"

// True if r is one of xs and no element is larger. Pure, so a
// contract can call it.
is_max :: fn(xs: []int, r: int) -> bool {
    found := false
    for x in xs {
        if x > r { return false }
        if x == r { found = true }
    }
    return found
}

max_of :: fn(xs: ..int) -> (r: int)
    requires len(xs) > 0
    ensures  is_max(xs, r)
{
    best := xs[0]
    for x in xs {
        if x > best { best = x }
    }
    return best
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", max_of(3, 9, 4), max_of(-2))
    return 0
}
