// rules: conf.impl.accept
// kind: test
// example: 22_4.w
// spec 22.4 A generic container with contracts and a test, with a main
mem :: import "std/mem"

pub Stack :: fn($T: type) -> type {
    return struct {
        items: []T      // internal: only this module can break the invariant
        count: int
    }
}

pub valid :: fn(s: *Stack($T)) -> bool {
    return s.count >= 0 && s.count <= len(s.items)
}

pub init :: fn($T: type, a: *Allocator, capacity: int) -> (Stack(T), Error)
    requires capacity > 0
    requires is_zeroable(T)          // checked at compile time, per instantiation
{
    items: []T
    items, err := mem.make(a, capacity)
    if err != ok { return _, err }
    return Stack(T).{ items = items, count = 0 }, ok
}

pub release :: fn(s: *Stack($T), a: *Allocator) {
    mem.free_slice(a, s.items)
    s.items = .{}
    s.count = 0
}

pub push :: fn(s: *Stack($T), x: T)
    requires valid(s)
    requires s.count < len(s.items)
    ensures  valid(s)
    ensures  s.count == old(s.count) + 1
{
    s.items[s.count] = x
    s.count += 1
}

pub pop :: fn(s: *Stack($T)) -> (top: T)
    requires valid(s) && s.count > 0
    ensures  s.count == old(s.count) - 1
{
    s.count -= 1
    return s.items[s.count]
}

pub peek :: fn(s: *Stack($T)) -> ?T {
    if s.count == 0 {
        return none
    }
    return s.items[s.count - 1]
}

test "push then pop" (sys: *System) {
    s, err := init(int, sys.alloc, 4)
    assert(err == ok)
    defer release(&s, sys.alloc)

    push(&s, 10)
    push(&s, 20)
    top := pop(&s)
    assert(top == 20, "expected 20, got %", top)
    if v := peek(&s) {
        assert(v == 10)
    } else {
        assert(false, "stack should not be empty")
    }
}

fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    s, err := init(string, sys.alloc, 3)
    if err != ok { return 1 }
    defer release(&s, sys.alloc)
    push(&s, "a")
    push(&s, "b")
    push(&s, "c")
    _ = fmt.print(sys.stdout, "% % %\n", pop(&s), pop(&s), s.count)
    if top := peek(&s) {
        _ = fmt.print(sys.stdout, "peek %\n", top)
    }
    n, e2 := init(f64, sys.alloc, 1)
    if e2 != ok { return 1 }
    push(&n, 2.5)
    _ = fmt.print(sys.stdout, "% %\n", pop(&n), peek(&n) == none)
    release(&n, sys.alloc)
    _ = fmt.print(sys.stdout, "%\n", type_name(Stack(int)))
    return 0
}
