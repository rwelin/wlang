fmt :: import "std/fmt"

is_sorted :: fn(xs: []int) -> bool {
    for i in 1..len(xs) {
        if xs[i - 1] > xs[i] { return false }
    }
    return true
}

main :: fn(sys: *System) -> int {
    xs := [_]int.{ 1, 3, 2 }
    assert(len(xs) > 0)                 // always checked
    audit(is_sorted(xs[..]), "input must be sorted")   // expensive: debug and test builds only
    _ = fmt.print(sys.stdout, "ok\n")
    return 0
}
