// The tests of std/list.

test "push, pop, insert, remove" (sys: *System) {
    l: List(int) = init(sys.alloc)
    defer release(&l)
    for i in 0..100 {
        err := push(&l, i * i)
        assert(err == ok)
    }
    assert(last(&l) == 99 * 99 && count(&l) == 100)
    top := pop(&l)
    assert(last(&l) == 98 * 98)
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
    l: List(string) = init(sys.alloc)
    defer release(&l)
    e1 := push(&l, "a")
    e2 := push(&l, "b")
    assert(e1 == ok && e2 == ok)
    b := pop(&l)
    assert(b == "b" && items(&l)[0] == "a")
}

testing :: import "std/testing"

test "reserve, push_slice, shrink, swap_remove and take" (sys: *System) {
    l: List(int) = init(sys.alloc)
    err := reserve(&l, 10)
    assert(err == ok && len(l.buf) == 10 && count(&l) == 0)
    xs := [5]int.{ 1, 2, 3, 4, 5 }
    err = push_slice(&l, xs[..])
    assert(err == ok && count(&l) == 5 && get(&l, 4) == 5)
    err = push_slice(&l, xs[..0])
    assert(err == ok && count(&l) == 5)
    v := swap_remove(&l, 1)
    assert(v == 2 && count(&l) == 4 && get(&l, 1) == 5)
    shrink(&l, 2)
    assert(count(&l) == 2 && get(&l, 1) == 5)
    s := take(&l)
    assert(len(s) == 2 && s[0] == 1 && count(&l) == 0)
    mem.free_slice(sys.alloc, s)
    e := take(&l)
    assert(len(e) == 0)
    release(&l)
}

test "push_slice leaves the list unchanged when it runs out of memory" (sys: *System) {
    xs := [9]int.{ 1, 2, 3, 4, 5, 6, 7, 8, 9 }
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.allocator(&f)
        l: List(int) = init(&a)
        err := push(&l, 0)
        if err == ok { err = push_slice(&l, xs[..]) }
        if err == ok {
            assert(count(&l) == 10 && get(&l, 9) == 9)
            release(&l)
            break
        }
        assert(err == testing.OutOfMemory && (count(&l) == 0 || count(&l) == 1))
        release(&l)
        n += 1
    }
    assert(n == 2)
}
