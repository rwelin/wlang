# std/soa

The struct-of-arrays form of a struct type, declared at module
scope by a macro (spec §18.13).

`@soa.derive(Particle, Particles, particles_make, particles_free,
particle_get, particle_set)` declares `Particles :: struct { pub len:
int; pub x: []f64; … }` with one slice per field of `Particle`, and the
functions that allocate, free, read and write it; the slices are
allocated with `mem.make` and freed with `mem.free_slice`.

Errors: `NotAStruct` (a failure at the invocation).

Declarations: [`NotAStruct`](#notastruct) · [`derive`](#derive)

## `NotAStruct`

```w
pub NotAStruct :: error "the type is not a struct type with zeroable fields"
```

The type argument is not a struct type, or it has a field whose type is
not zeroable or a field named `len`.

## `derive`

```w
pub derive :: fn($T: type, s: code, make: code, free: code, get: code, set: code) -> (code, Error(ast.Failure))
```

Declares the struct-of-arrays type `s` of struct type T (a `pub len`
and a `pub` slice per field of T, with the field's name) and
`make :: fn(a: *Allocator, n: int) -> (s, Error)` (n zero elements),
`free :: fn(a: *Allocator, v: s)`, `get :: fn(v: *s, i: int) -> T`
and `set :: fn(v: *s, i: int, x: T)` (both `requires 0 <= i && i <
v.len`).

Errors: `NotAStruct` if T is not a struct type whose fields are
zeroable and not named `len`.

Example:

```w
Particle :: struct { x: f64; y: f64 }
@soa.derive(Particle, Particles, particles_make, particles_free, particle_get, particle_set)

ps, err := particles_make(sys.alloc, 100)
assert(err == ok)
defer particles_free(sys.alloc, ps)
particle_set(&ps, 7, Particle.{ x = 1.0, y = 2.0 })
sum := 0.0
for x in ps.x { sum += x }     // one field, contiguous
assert(sum == 1.0 && particle_get(&ps, 7).y == 2.0)
```

