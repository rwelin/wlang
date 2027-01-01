// The examples of std/list, shown in its reference (std/STYLE.md §11).
list :: import "std/list"
mem  :: import "std/mem"

test "example: list" (sys: *System) {
    l: list.List(int) = list.init(sys.alloc)
    defer list.release(&l)
    for i in 0..10 {
        err := list.push(&l, i * i)
        assert(err == ok)
    }
    sum := 0
    for x in list.items(&l) { sum += x }
    assert(list.last(&l) == 81)      // reads the last element
    top := list.pop(&l)              // removes it
    assert(sum == 285 && top == 81 && list.count(&l) == 9)
}

test "example: list.take" (sys: *System) {
    l: list.List(int) = list.init(sys.alloc)
    xs := [3]int.{ 1, 2, 3 }
    err := list.push_slice(&l, xs[..])
    assert(err == ok)
    s := list.take(&l)          // s owns the storage now; l is empty
    defer mem.free_slice(sys.alloc, s)
    assert(len(s) == 3 && list.count(&l) == 0)
}
