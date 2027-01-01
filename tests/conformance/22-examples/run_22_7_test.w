// rules: conf.impl.accept
// kind: test
// example: 22_7.w
// spec 22.7 An allocator in unsafe code, with a main
raw :: import "std/raw"
mem :: import "std/mem"

// A bump allocator over one chunk obtained from a parent allocator.
pub Bump :: struct {
    parent: *Allocator
    chunk:  raw.Block
    used:   int
}

pub bump :: fn(parent: *Allocator, size: int) -> (Bump, Error)
    requires size > 0
{
    chunk := raw.Block.{}
    err := ok
    unsafe {
        chunk, err = parent.alloc(parent.data, size, 16)
    }
    if err != ok { return _, err }
    return Bump.{ parent = parent, chunk = chunk, used = 0 }, ok
}

bump_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    requires size >= 0 && align > 0 && align <= 16
{
    b := from_any(Bump, data)
    start := (b.used + align - 1) / align * align
    if start + size > b.chunk.size {
        return _, mem.OutOfMemory
    }
    b.used = start + size
    // Interior block under the chunk's header: objects need no headers of their own.
    return raw.Block.{ addr = raw.offset(b.chunk.addr, start), header = b.chunk.header, size = size }, ok
}

bump_free :: unsafe fn(data: any, block: raw.Block) {
    // Nothing: memory is reclaimed by reset, which invalidates every pointer at once.
}

pub allocator :: fn(b: *Bump) -> Allocator {
    return Allocator.{ data = to_any(b), alloc = bump_alloc, free = bump_free }
}

pub reset :: fn(b: *Bump) {
    live := false
    unsafe {
        live = raw.bump_gen(b.chunk.header)    // every pointer handed out is now stale
    }
    assert(live, "bump chunk ran out of generations")
    b.used = 0
}

pub release :: fn(b: *Bump) {
    unsafe {
        b.parent.free(b.parent.data, b.chunk)
    }
}

test "reset invalidates" (sys: *System) {
    b, err := bump(sys.alloc, 4096)
    assert(err == ok)
    defer release(&b)
    al := allocator(&b)

    p, err := mem.new(&al, 42)
    assert(err == ok)
    assert(p.* == 42)
    reset(&b)
    // p.* would now trap: "stale: use after free".
}

fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    b, err := bump(sys.alloc, 256)
    if err != ok { return 1 }
    defer release(&b)
    al := allocator(&b)
    xs: []i32
    xs, e2 := mem.make(&al, 10)
    if e2 != ok { return 1 }
    for i in 0..10 { xs[i] = cast(i32, i * 3) }
    _ = fmt.print(sys.stdout, "% % used %\n", xs[0], xs[9], b.used)
    big: []u8
    big, e3 := mem.make(&al, 1000)
    _ = fmt.print(sys.stdout, "%\n", e3)
    reset(&b)
    _ = fmt.print(sys.stdout, "%\n", xs[1])     // stale: traps
    return 0
}
