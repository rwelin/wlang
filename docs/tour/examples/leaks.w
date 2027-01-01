mem  :: import "std/mem"
list :: import "std/list"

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
    assert(list.get(&l, 4) == 16)
}

test "forgot to free" (sys: *System) {
    p, err := mem.new(sys.alloc, 1234)
    assert(err == ok)
    assert(p.* == 1234)
}

test "arithmetic" {
    x := 7
    assert(x / 2 == 3, "expected 3, got %", x / 2)
    assert(x % 2 == 0, "% is odd", x)
}
