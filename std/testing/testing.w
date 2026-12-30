// std/testing: fakes for tests. `failing` is an allocator that fails from
// its n-th allocation on, for sweeps over every allocation an operation
// makes; `faulty_reader` reads a slice in short pieces and can fail at an
// offset, for every consumer of a stream.
//
// Errors: `OutOfMemory` from `failing`; `IoFailure` from `faulty_reader`.
core :: import "std/core"
raw  :: import "std/raw"

// The error of a failing allocator.
pub OutOfMemory :: core.OutOfMemory
// The error of a faulty reader at its fault.
pub IoFailure :: core.IoFailure
// A source of bytes (`core.Reader`).
pub Reader :: core.Reader

// An allocator that fails (`failing`).
pub Failing :: struct {
    parent: *Allocator
    left:   int     // allocations that still succeed
    made:   int     // allocations attempted
}

// Returns the state of an allocator whose first n allocations succeed,
// from parent, and whose later ones fail with `OutOfMemory`; free always
// works.
//
// An OOM sweep runs an operation with n = 0, 1, 2, … until it succeeds,
// and checks that each failure leaves its object unchanged and leaks
// nothing.
pub failing :: fn(parent: *Allocator, n: int) -> Failing
    requires n >= 0
{
    return Failing.{ parent = parent, left = n }
}

// Returns the allocator of f.
//
// f must outlive it. It has no `resize`, so every growth allocates.
pub failing_allocator :: fn(f: *Failing) -> Allocator {
    return Allocator.{ data = to_any(f), alloc = failing_alloc, free = failing_free }
}

// Returns the number of allocations f was asked for, failed ones included.
//
// Pure.
pub attempts :: fn(f: *Failing) -> int { return f.made }

failing_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error) {
    f := from_any(Failing, data)
    f.made += 1
    if f.left == 0 { return _, OutOfMemory }
    f.left -= 1
    return f.parent.alloc(f.parent.data, size, align)
}

failing_free :: unsafe fn(data: any, block: raw.Block) {
    f := from_any(Failing, data)
    f.parent.free(f.parent.data, block)
}

// The state of a reader over a slice that misbehaves (`faulty_reader`):
// plain data, so a literal makes one.
pub Faulty :: struct {
    pub b:       []u8   // the bytes to read (a view)
    pub pos:     int    // the offset of the next byte
    pub chunk:   int    // the most bytes one read returns; 0 means no limit
    pub fail_at: ?int   // the offset at which reads fail with `IoFailure`
}

// Returns a Reader that reads f.b from f.pos on, at most f.chunk bytes per
// call, and fails with `IoFailure` once it reaches f.fail_at (where it
// would otherwise return a byte or the end).
//
// f must outlive the Reader.
pub faulty_reader :: fn(f: *Faulty) -> Reader {
    return Reader.{ data = to_any(f), read = faulty_read }
}

faulty_read :: fn(data: any, buf: []u8) -> (n: int, err: Error) {
    f := from_any(Faulty, data)
    end := len(f.b)
    if at := f.fail_at {
        if f.pos >= at { return 0, IoFailure }
        end = min(end, at)
    }
    k := min(len(buf), end - f.pos)
    if f.chunk > 0 { k = min(k, f.chunk) }
    for i in 0..k { buf[i] = f.b[f.pos + i] }
    f.pos += k
    return k, ok
}
