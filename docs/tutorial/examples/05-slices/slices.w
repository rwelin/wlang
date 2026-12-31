fmt :: import "std/fmt"

// Doubles every element in place: for &x gives a pointer to each.
double_all :: fn(xs: []int) {
    for &x in xs {
        x.* *= 2
    }
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    a := [5]int.{ 1, 2, 3, 4, 5 }     // an array: five ints, a value
    b := a                            // copies all five
    mid := a[1..4]                    // a slice: a view of a[1], a[2], a[3]
    double_all(mid)
    _ = fmt.print(out, "a = % % % % %\n", a[0], a[1], a[2], a[3], a[4])
    _ = fmt.print(out, "b = % % % % %\n", b[0], b[1], b[2], b[3], b[4])
    _ = fmt.print(out, "len(mid) = %, mid[0] = %\n", len(mid), mid[0])

    whole := a[..]                    // a[0..5]
    tail := whole[3..]                // a[3..5]
    _ = fmt.print(out, "tail has % elements, the last is %\n", len(tail), tail[len(tail) - 1])
    _ = fmt.print(out, "tail[2] = %\n", tail[2])
    return 0
}
