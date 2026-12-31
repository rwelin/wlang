fmt :: import "std/fmt"

// A variadic parameter receives its arguments as a slice.
sum :: fn(xs: ..int) -> int {
    total := 0
    for x in xs {
        total += x
    }
    return total
}

mean :: fn(xs: ..int) -> int
    requires len(xs) > 0
{
    return sum(..xs) / len(xs)      // ..xs passes a slice on as the arguments
}

main :: fn(sys: *System) -> int {
    scores := [_]int.{ 90, 72, 85 }
    total := sum(..scores[..])
    assert(total == 247, "the scores add up to %", total)

    // A function can be declared inside another one; it can't use the
    // outer function's locals, because W has no closures.
    show :: fn(w: *fmt.Writer, label: string, v: int) {
        _ = fmt.print(w, "%: %\n", label, v)
    }
    show(sys.stdout, "sum()", sum())
    show(sys.stdout, "sum(1, 2, 3)", sum(1, 2, 3))
    show(sys.stdout, "total", total)
    show(sys.stdout, "mean", mean(..scores[..]))
    return 0
}
