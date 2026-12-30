// The examples of std/list, shown in its reference (std/STYLE.md §11).
list :: import "std/list"

test "example: list" (sys: *System) {
    l := list.init(int, sys.alloc)
    defer list.release(&l)
    for i in 0..10 {
        err := list.push(&l, i * i)
        assert(err == ok)
    }
    sum := 0
    for x in list.items(&l) { sum += x }
    last := list.pop(&l)
    assert(sum == 285 && last == 81 && list.count(&l) == 9)
}
