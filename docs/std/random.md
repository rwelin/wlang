# std/random

Random numbers. The `Random` capability (`sys.random`)
gives random bytes from the system (`fill`, `bits64`); a `Gen` is a
fast deterministic generator (xoshiro256**, seeded by splitmix64) for
everything that needs many numbers or the same numbers again: seed it
with `gen(seed)` for reproducible runs, or with `gen_from(r)` from the
system. `gen_random` turns a `Gen` into a `Random`, for tests.

Errors: the `Random`'s (`IoFailure` from the system's source,
`Unsupported` from `unsupported`).

```w
// a generator seeded from the system, for many numbers
g, err := random.gen_from(sys.random)
assert(err == ok)
die := random.range(&g, 1, 7)
assert(die >= 1 && die <= 6)
```

Declarations: [`Random`](#random) · [`Unsupported`](#unsupported) · [`fill`](#fill) · [`bits64`](#bits64) · [`unsupported`](#unsupported-1) · [`Gen`](#gen) · [`gen`](#gen-1) · [`gen_from`](#gen_from) · [`next`](#next) · [`below`](#below) · [`range`](#range) · [`float01`](#float01) · [`shuffle`](#shuffle) · [`gen_random`](#gen_random)

## `Random`

```w
pub Random :: core.Random
```

The random-bytes capability (`core.Random`).

## `Unsupported`

```w
pub Unsupported :: core.Unsupported
```

The error of `unsupported`'s fill.

## `fill`

```w
pub fill :: fn(r: *Random, buf: []u8) -> Error
```

Fills buf with random bytes from r.

Errors: r's.

## `bits64`

```w
pub bits64 :: fn(r: *Random) -> (u64, Error)
```

Returns 64 random bits from r.

Errors: r's.

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Random
```

Returns a Random whose fill fails with `Unsupported`. data is its
`data` (std.cap.unsupported).

## `Gen`

```w
pub Gen :: struct { … }
```

A deterministic generator: xoshiro256** (Blackman and Vigna). Plain
data: a copy continues the same sequence independently. The zero value
is valid and behaves as `gen(0)`.

## `gen`

```w
pub gen :: fn(seed: u64) -> Gen
```

Returns the generator for seed: its state is four outputs of
splitmix64 started at seed.

Pure.

Example:

```w
// the same seed gives the same numbers
g := random.gen(42)
h := random.gen(42)
x := random.next(&g)
y := random.next(&h)
assert(x == y)
cards := [5]int.{ 1, 2, 3, 4, 5 }
random.shuffle(&g, cards[..])
sum := 0
for c in cards { sum += c }
assert(sum == 15)
```

## `gen_from`

```w
pub gen_from :: fn(r: *Random) -> (Gen, Error)
```

Returns a generator seeded with 64 random bits from r.

Errors: r's.

## `next`

```w
pub next :: fn(g: *Gen) -> u64
```

Returns the next 64 bits of g.

## `below`

```w
pub below :: fn(g: *Gen, n: u64) -> (res: u64)
    requires n > 0
    ensures res < n
```

Returns a number in 0…n-1, every one equally likely (rejection of the
few values that would bias `% n`).

## `range`

```w
pub range :: fn(g: *Gen, lo: i64, hi: i64) -> (res: i64)
    requires lo < hi
    ensures res >= lo && res < hi
```

Returns a number in lo…hi-1, every one equally likely.

## `float01`

```w
pub float01 :: fn(g: *Gen) -> (res: f64)
    ensures res >= 0.0 && res < 1.0
```

Returns a number in [0, 1): a multiple of 2⁻⁵³, every one equally likely.

## `shuffle`

```w
pub shuffle :: fn(g: *Gen, xs: []$T)
```

Puts xs in a random order, every order equally likely (Fisher–Yates).

Cost: instantiates 1 function per T.

## `gen_random`

```w
pub gen_random :: fn(g: *Gen) -> Random
```

Returns a Random whose bytes are g's numbers (little-endian, eight
bytes per number, the rest of the last one dropped): a deterministic
source for tests and reproducible runs.

g must outlive it.

Example:

```w
// a deterministic Random for code that takes one
g := random.gen(7)
r := random.gen_random(&g)
x, err := random.bits64(&r)
h := random.gen(7)
y := random.next(&h)
assert(err == ok && x == y)
```

