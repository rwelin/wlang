// The tests of std/list.

test "push, pop, insert, remove" (sys: *System) {
    l := init(int, sys.alloc)
    defer release(&l)
    for i in 0..100 {
        err := push(&l, i * i)
        assert(err == ok)
    }
    top := pop(&l)
    assert(count(&l) == 99 && get(&l, 9) == 81 && top == 99 * 99)
    err := insert(&l, 0, -1)
    assert(err == ok && get(&l, 0) == -1 && get(&l, 1) == 0)
    was := remove_at(&l, 1)
    assert(was == 0 && get(&l, 1) == 1 && count(&l) == 99)
    set(&l, 2, 7)
    s := 0
    for x in items(&l) { s += x }
    assert(s == 328350 - 9801 - 4 + 7 - 1)
    clear(&l)
    assert(count(&l) == 0)
}

test "a list of strings" (sys: *System) {
    l := init(string, sys.alloc)
    defer release(&l)
    e1 := push(&l, "a")
    e2 := push(&l, "b")
    assert(e1 == ok && e2 == ok)
    b := pop(&l)
    assert(b == "b" && items(&l)[0] == "a")
}
