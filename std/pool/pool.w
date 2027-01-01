// std/pool: values addressed by generational handles (spec §18.6), the
// recommended way to build linked structures. `add` stores a value in a
// slot and returns a `Handle`; `remove` makes every handle to the slot
// invalid, and a later `add` may reuse the slot under a new handle.
// Handles are 8-byte plain data and stay valid when the pool grows.
//
// Errors: `OutOfMemory`.
mem :: import "std/mem"

// A handle is {index, gen}. A slot starts at generation 1; remove bumps
// it, and a slot whose generation reaches GEN_RETIRED is retired (never
// reused).
GEN_RETIRED : u32 : 0xFFFF_FFFF

// Returns the type of a handle to a T in a pool (spec std.pool.handle).
//
// Its zero value is never valid.
pub Handle :: fn($T: type) -> type {
    return struct {
        index: u32
        gen:   u32      // 0 never names a live slot: the zero handle is invalid
    }
}

// Returns the type of a pool of T.
//
// A pool holds its allocator, so it has no zero value: make one with
// `init` and free it with `release`.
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

// Returns an empty pool that allocates from a; it allocates nothing yet.
// T comes from the expected type (spec generic.infer.expected):
// `p: Pool(Node) = init(a)`.
pub init :: fn(a: *Allocator) -> Pool($T) {
    return Pool(T).{ alloc = a }
}

// Frees p's storage and leaves it empty; every handle becomes invalid.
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

// Stores v in p and returns a new handle to it.
//
// Errors: `OutOfMemory` (p is unchanged).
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

// Reports whether h is valid in p: returned by `add` and not removed
// since (spec std.pool.valid).
//
// Pure.
pub valid :: fn(p: *Pool($T), h: Handle(T)) -> bool {
    return cast(int, h.index) < p.used && h.gen != 0 && p.gens[cast(int, h.index)] == h.gen &&
        p.live[cast(int, h.index)]
}

// Returns a pointer to the value of h.
//
// The pointer is stale once the pool grows or is released, so keep
// handles, not pointers.
pub get :: fn(p: *Pool($T), h: Handle(T)) -> *T
    requires valid(p, h)
{
    return &p.slots[cast(int, h.index)]
}

// Returns a pointer to the value of h, or none if h is not valid.
//
// The pointer is stale once the pool grows or is released.
pub try_get :: fn(p: *Pool($T), h: Handle(T)) -> ?*T {
    if !valid(p, h) { return none }
    return &p.slots[cast(int, h.index)]
}

// Removes the value of h; every handle to it becomes invalid.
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

// Returns the number of valid handles of p.
//
// Pure.
pub count :: fn(p: *Pool($T)) -> int { return p.count }

// Returns h as a u64, for hashing, comparing and serialising handles.
//
// Pure.
pub bits :: fn(h: Handle($T)) -> u64 {
    return cast(u64, h.gen) << 32 | cast(u64, h.index)
}
