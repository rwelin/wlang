// spec 22.4 A generic container with contracts and a test [v0] (extracted verbatim)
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
    items, err := mem.make(T, a, capacity)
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
