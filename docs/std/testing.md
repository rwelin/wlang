# std/testing

Fakes for tests. `failing` is an allocator that fails from
its n-th allocation on, for sweeps over every allocation an operation
makes; `faulty_reader` reads a slice in short pieces and can fail at an
offset, for every consumer of a stream.

Errors: `OutOfMemory` from `failing`; `IoFailure` from `faulty_reader`.

Declarations: [`OutOfMemory`](#outofmemory) · [`IoFailure`](#iofailure) · [`Reader`](#reader) · [`Failing`](#failing) · [`failing`](#failing-1) · [`failing_allocator`](#failing_allocator) · [`attempts`](#attempts) · [`Faulty`](#faulty) · [`faulty_reader`](#faulty_reader)

## `OutOfMemory`

```w
pub OutOfMemory :: core.OutOfMemory
```

The error of a failing allocator.

## `IoFailure`

```w
pub IoFailure :: core.IoFailure
```

The error of a faulty reader at its fault.

## `Reader`

```w
pub Reader :: core.Reader
```

A source of bytes (`core.Reader`).

## `Failing`

```w
pub Failing :: struct { … }
```

An allocator that fails (`failing`).

## `failing`

```w
pub failing :: fn(parent: *Allocator, n: int) -> Failing
    requires n >= 0
```

Returns the state of an allocator whose first n allocations succeed,
from parent, and whose later ones fail with `OutOfMemory`; free always
works.

An OOM sweep runs an operation with n = 0, 1, 2, … until it succeeds,
and checks that each failure leaves its object unchanged and leaks
nothing.

Example:

```w
// an OOM sweep: every allocation of the operation fails once
n := 0
while true {
    f := testing.failing(sys.alloc, n)
    a := testing.failing_allocator(&f)
    l := list.init(int, &a)
    err := ok
    for i in 0..20 {
        if err == ok { err = list.push(&l, i) }
    }
    list.release(&l)
    if err == ok { break }
    assert(err == testing.OutOfMemory)
    n += 1
}
assert(n == 4)      // 4, 8, 16 and 32 elements
```

## `failing_allocator`

```w
pub failing_allocator :: fn(f: *Failing) -> Allocator
```

Returns the allocator of f.

f must outlive it. It has no `resize`, so every growth allocates.

## `attempts`

```w
pub attempts :: fn(f: *Failing) -> int
```

Returns the number of allocations f was asked for, failed ones included.

Pure.

## `Faulty`

```w
pub Faulty :: struct {
    pub b:       []u8   // the bytes to read (a view)
    pub pos:     int    // the offset of the next byte
    pub chunk:   int    // the most bytes one read returns; 0 means no limit
    pub fail_at: ?int   // the offset at which reads fail with `IoFailure`
}
```

The state of a reader over a slice that misbehaves (`faulty_reader`):
plain data, so a literal makes one.

## `faulty_reader`

```w
pub faulty_reader :: fn(f: *Faulty) -> Reader
```

Returns a Reader that reads f.b from f.pos on, at most f.chunk bytes per
call, and fails with `IoFailure` once it reaches f.fail_at (where it
would otherwise return a byte or the end).

f must outlive the Reader.

Example:

```w
data := [5]u8.{ 1, 2, 3, 4, 5 }
f := testing.Faulty.{ b = data[..], chunk = 2, fail_at = 3 }
r := testing.faulty_reader(&f)
buf: [8]u8
n, err := io.read(&r, buf[..])
assert(n == 2 && err == ok)
n, err = io.read(&r, buf[..])
assert(n == 1 && err == ok)
n, err = io.read(&r, buf[..])
assert(n == 0 && err == testing.IoFailure)
```

