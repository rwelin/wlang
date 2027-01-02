// rules: trap.report.std_caller ctarget.std_caller trap.report.format
// kind: trap
// A trap located in std has a "called from" line with the innermost call
// made by non-std code: here the call in `grow_all`, a function that
// sort.sort calls back, not the call of sort.sort in main. The c target
// writes the line only in test builds (std_called_from.c.stderr).
list :: import "std/list"
sort :: import "std/sort"

grow_all :: fn(a: *list.List(int), b: *list.List(int)) -> bool {
    _ = list.reserve(a, 9223372036854775807)
    return false
}

main :: fn(sys: *System) -> int {
    x: list.List(int) = list.init(sys.alloc)
    y: list.List(int) = list.init(sys.alloc)
    _ = list.push(&x, 1)
    _ = list.push(&y, 2)
    ls := [2]*list.List(int).{ &x, &y }
    sort.sort(ls[..], grow_all)
    return 0
}
