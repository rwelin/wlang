// rules: trap.report.std_caller ctarget.std_caller trap.path.test
// kind: test
// In a test run every backend, the c target included, writes the "called
// from" line of a trap located in std: the innermost call made by non-std
// code. A trap located in non-std code has none, even when std called it.
list :: import "std/list"
sort :: import "std/sort"

grow :: fn(l: *list.List(int)) {
    _ = list.reserve(l, 9223372036854775807)
}

test "a trap in std" (sys: *System) {
    l: list.List(int) = list.init(sys.alloc)
    _ = list.push(&l, 1)
    grow(&l)
}

no_less :: fn(a: int, b: int) -> bool {
    assert(a == b)
    return false
}

test "a trap in a function std calls" {
    xs := [2]int.{ 1, 2 }
    sort.sort(xs[..], no_less)
}
