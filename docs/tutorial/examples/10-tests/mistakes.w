check :: import "std/check"
fmt   :: import "std/fmt"
mem   :: import "std/mem"

average :: fn(xs: []int) -> int
    requires len(xs) > 0
{
    total := 0
    for x in xs { total += x }
    return total / len(xs)
}

test "average of three" {
    xs := [_]int.{ 1, 2, 4 }
    @check.eq(average(xs[..]), 2)
}

test "average rounds down" {
    xs := [_]int.{ -1, -2 }
    @check.eq(average(xs[..]), -2)
}

test "forgot to free" (sys: *System) {
    xs: []int
    xs, err := mem.make(sys.alloc, 10)
    assert(err == ok)
    _ = fmt.print(sys.stdout, "made % ints\n", len(xs))
    assert(average(xs) == 0)
}

test "empty input" {
    none_yet : []int
    _ = average(none_yet)
}
