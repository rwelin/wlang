check   :: import "std/check"
mem     :: import "std/mem"
testing :: import "std/testing"

// n copies of x in a new slice from a; free it with mem.free_slice.
repeat :: fn(a: *Allocator, x: int, n: int) -> ([]int, Error)
    requires n >= 0
{
    xs: []int
    xs = mem.make(a, n) else err { return _, err }
    for &v in xs { v.* = x }
    return xs, ok
}

// A pair of slices: two allocations, so the second can fail after the first.
pair :: fn(a: *Allocator, n: int) -> ([]int, []int, Error)
    requires n >= 0
{
    xs := repeat(a, 1, n) else err { return _, _, err }
    ys := repeat(a, 2, n) else err {
        mem.free_slice(a, xs)           // without this, the sweep finds a leak
        return _, _, err
    }
    return xs, ys, ok
}

test "pair survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.failing_allocator(&f)
        xs, ys, err := pair(&a, 3)
        if err == ok {
            @check.eq(xs[2] + ys[2], 3)
            mem.free_slice(&a, xs)
            mem.free_slice(&a, ys)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        n += 1
    }
    @check.eq(n, 2)
}
