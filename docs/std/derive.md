# std/derive

Equality and hashing of a type, declared at module scope
by macros (spec §18.13).

`@derive.eq(Point, point_eq)` declares `point_eq :: fn(a: Point, b:
Point) -> bool`, which compares field by field; `@derive.hash(Point,
point_hash)` declares a hash function that agrees with it. Fields of
struct, array and optional types are compared and hashed element by
element, the others with `==` and the hashes of `std/map`.

Errors: `Unsupported` (a failure at the invocation: a part of the type
has no equality or no hash).

Declarations: [`Unsupported`](#unsupported) · [`eq`](#eq) · [`hash`](#hash) · [`combine`](#combine)

## `Unsupported`

```w
pub Unsupported :: error "the type has a part without equality or hash"
```

A part of the type has no equality (a slice, a union, a function,
`any`) or, for `hash`, no hash (also floats).

## `eq`

```w
pub eq :: fn($T: type, name: code) -> (code, Error(ast.Failure))
```

Declares the pure `name :: fn(a: T, b: T) -> bool`, true iff a and b
are equal field by field, in declaration order.

Errors: `Unsupported` if a part of T has no equality.

Example:

```w
Point :: struct { x: int; y: int; name: string }
@derive.eq(Point, point_eq)
@derive.hash(Point, point_hash)

a := Point.{ x = 1, y = 2, name = "a" }
b := a
assert(point_eq(a, b))
b.y = 3
assert(!point_eq(a, b))
```

## `hash`

```w
pub hash :: fn($T: type, name: code) -> (code, Error(ast.Failure))
```

Declares the pure `name :: fn(v: T) -> u64`, which combines the hashes
of the fields in declaration order (strings with `map.hash_string`;
integers, enums, runes and `bool` with `map.hash_int`), so that values
equal by `eq` have equal hashes.

Errors: `Unsupported` if a part of T has no hash.

Example:

```w
a := Point.{ x = 1, y = 2, name = "a" }
assert(point_hash(a) == point_hash(Point.{ x = 1, y = 2, name = "a" }))
```

## `combine`

```w
pub combine :: fn(h: u64, x: u64) -> u64
```

Combines h with x (the step of `hash`): `(h ^ x) *% 1099511628211`.

Pure.

