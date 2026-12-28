// std/list: a growable array List(T) (stage-0 API, see std/README.md).
mem :: import "std/mem"

pub List :: fn($T: type) -> type {
    return struct {
        alloc: *Allocator
        buf:   []T      // the allocation; buf[..count] are the elements
        count: int
    }
}

pub init :: fn($T: type, a: *Allocator) -> List(T) {
    return List(T).{ alloc = a }
}

pub release :: fn(l: *List($T)) {
    mem.free_slice(l.alloc, l.buf)
    l.buf = .{}
    l.count = 0
}

pub count :: fn(l: *List($T)) -> int { return l.count }

// The elements as a slice (stale once the list grows or is released).
pub items :: fn(l: *List($T)) -> []T { return l.buf[..l.count] }

pub push :: fn(l: *List($T), v: T) -> Error
    ensures l.count >= 0
{
    if l.count == len(l.buf) {
        n := 2 * len(l.buf)
        if n < 4 { n = 4 }
        b, err := mem.grow(l.alloc, l.buf, n, v)
        if err != ok { return err }
        l.buf = b
    }
    l.buf[l.count] = v
    l.count += 1
    return ok
}

pub pop :: fn(l: *List($T)) -> T
    requires l.count > 0
{
    l.count -= 1
    return l.buf[l.count]
}

pub get :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
{
    return l.buf[i]
}

pub set :: fn(l: *List($T), i: int, v: T)
    requires i >= 0 && i < l.count
{
    l.buf[i] = v
}

pub insert :: fn(l: *List($T), i: int, v: T) -> Error
    requires i >= 0 && i <= l.count
{
    err := push(l, v)
    if err != ok { return err }
    k := l.count - 1
    while k > i {
        l.buf[k] = l.buf[k - 1]
        k -= 1
    }
    l.buf[i] = v
    return ok
}

pub remove_at :: fn(l: *List($T), i: int) -> T
    requires i >= 0 && i < l.count
{
    v := l.buf[i]
    for k in i..l.count - 1 { l.buf[k] = l.buf[k + 1] }
    l.count -= 1
    return v
}

pub clear :: fn(l: *List($T)) { l.count = 0 }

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
