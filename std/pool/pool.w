// std/pool (spec §18.6): generational handles, the recommended way to build
// linked structures.  A handle is {index, gen}.  A slot starts at
// generation 1; remove bumps it, so every handle to the removed value is
// invalid from then on; a slot whose generation reaches 0xFFFF_FFFF is
// retired (never reused).
mem :: import "std/mem"

GEN_RETIRED : u32 : 0xFFFF_FFFF

pub Handle :: fn($T: type) -> type {
    return struct {
        index: u32
        gen:   u32      // 0 never names a live slot: the zero handle is invalid
    }
}

pub Pool :: fn($T: type) -> type {
    return struct {
        alloc: *Allocator
        slots: []T
        gens:  []u32    // generation of each slot (live handles carry it)
        live:  []bool
        free:  []u32    // stack of free slot indices (capacity len(slots))
        nfree: int
        used:  int      // slots ever handed out (slots[used..] are fresh)
        count: int
    }
}

pub init :: fn($T: type, a: *Allocator) -> Pool(T) {
    return Pool(T).{ alloc = a }
}

pub release :: fn(p: *Pool($T)) {
    mem.free_slice(p.alloc, p.slots)
    mem.free_slice(p.alloc, p.gens)
    mem.free_slice(p.alloc, p.live)
    mem.free_slice(p.alloc, p.free)
    p.slots = .{}
    p.gens = .{}
    p.live = .{}
    p.free = .{}
    p.nfree = 0
    p.used = 0
    p.count = 0
}

// Room for one more fresh slot; v is the fill value for new slots.
reserve :: fn(p: *Pool($T), v: T) -> Error {
    if p.used < len(p.slots) { return ok }
    n := 2 * len(p.slots)
    if n < 8 { n = 8 }
    slots, e1 := mem.grow(p.alloc, p.slots, n, v)
    if e1 != ok { return e1 }
    p.slots = slots
    gens, e2 := mem.grow(p.alloc, p.gens, n, cast(u32, 0))
    if e2 != ok { return e2 }
    p.gens = gens
    live, e3 := mem.grow(p.alloc, p.live, n, false)
    if e3 != ok { return e3 }
    p.live = live
    fr, e4 := mem.grow(p.alloc, p.free, n, cast(u32, 0))
    if e4 != ok { return e4 }
    p.free = fr
    return ok
}

pub add :: fn(p: *Pool($T), v: T) -> (Handle(T), Error) {
    i := 0
    if p.nfree > 0 {
        p.nfree -= 1
        i = cast(int, p.free[p.nfree])
    } else {
        err := reserve(p, v)
        if err != ok { return _, err }
        i = p.used
        p.used += 1
        p.gens[i] = 1
    }
    p.slots[i] = v
    p.live[i] = true
    p.count += 1
    return Handle(T).{ index = cast(u32, i), gen = p.gens[i] }, ok
}

pub valid :: fn(p: *Pool($T), h: Handle(T)) -> bool {
    return cast(int, h.index) < p.used && h.gen != 0 && p.gens[cast(int, h.index)] == h.gen &&
        p.live[cast(int, h.index)]
}

pub get :: fn(p: *Pool($T), h: Handle(T)) -> *T
    requires valid(p, h)
{
    return &p.slots[cast(int, h.index)]
}

pub try_get :: fn(p: *Pool($T), h: Handle(T)) -> ?*T {
    if !valid(p, h) { return none }
    return &p.slots[cast(int, h.index)]
}

pub remove :: fn(p: *Pool($T), h: Handle(T))
    requires valid(p, h)
{
    i := cast(int, h.index)
    p.live[i] = false
    p.count -= 1
    p.gens[i] += 1
    if p.gens[i] == GEN_RETIRED { return }     // retired: never reused
    p.free[p.nfree] = h.index
    p.nfree += 1
}

pub count :: fn(p: *Pool($T)) -> int { return p.count }

pub bits :: fn(h: Handle($T)) -> u64 {
    return cast(u64, h.gen) << 32 | cast(u64, h.index)
}

Node :: struct { value: int; next: Handle(Node) }

test "add, get, remove, stale handles" (sys: *System) {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)
    p := init(string, &a)
    h1, e1 := add(&p, "one")
    h2, e2 := add(&p, "two")
    assert(e1 == ok && e2 == ok && count(&p) == 2)
    assert(get(&p, h1).* == "one" && get(&p, h2).* == "two")
    remove(&p, h1)
    assert(!valid(&p, h1) && try_get(&p, h1) == none && count(&p) == 1)
    h3, e3 := add(&p, "three")        // reuses slot 0 with a new generation
    assert(e3 == ok && h3.index == h1.index && bits(h3) != bits(h1))
    assert(!valid(&p, h1) && get(&p, h3).* == "three")
    zero: Handle(string)
    assert(!valid(&p, zero))
    for i in 0..100 {
        _, e := add(&p, "more")
        assert(e == ok)
    }
    assert(count(&p) == 102 && get(&p, h2).* == "two")
    release(&p)
    assert(mem.live_blocks(&tr) == 0)
}

test "a linked list through handles" (sys: *System) {
    p := init(Node, sys.alloc)
    defer release(&p)
    head: Handle(Node)
    for i in 0..10 {
        h, err := add(&p, Node.{ value = i, next = head })
        assert(err == ok)
        head = h
    }
    total := 0
    while true {
        n := try_get(&p, head)
        if n == none { break }
        total += unwrap(n).value
        head = unwrap(n).next
    }
    assert(total == 45)
}
