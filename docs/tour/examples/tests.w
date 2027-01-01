list :: import "std/list"
fmt  :: import "std/fmt"

squares :: fn(a: *Allocator, n: int) -> (list.List(int), Error) {
    l: list.List(int) = list.init(a)
    for i in 0..n {
        err := list.push(&l, i * i)
        if err != ok { return _, err }
    }
    return l, ok
}

test "squares" (sys: *System) {
    l, err := squares(sys.alloc, 5)
    assert(err == ok)
    defer list.release(&l)
    assert(list.count(&l) == 5)
    assert(list.get(&l, 4) == 16)
}

test "integer division truncates" {
    x := -7
    assert(x / 2 == -3)
    assert(x % 2 == 1, "expected 1, got %", x % 2)
}

test "output is shown on failure" (sys: *System) {
    _ = fmt.print(sys.stdout, "about to fail\n")
    assert(1 + 1 == 3)
}
