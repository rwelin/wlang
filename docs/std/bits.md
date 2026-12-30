# std/bits

Bit operations on unsigned integers (spec §18.4, std.bits.api).
Each function takes any unsigned integer type T (u8, u16, u32, u64,
uint); W is the bit width of T. Every result is exact and the same on
every backend; a backend may implement a call as one instruction.

```w
x: u8 = 0b0001_0110
assert(bits.popcount(x) == 3 && bits.clz(x) == 3 && bits.ctz(x) == 1)
assert(bits.rotl(x, 4) == 0b0110_0001 && bits.bswap(cast(u16, 0x1234)) == 0x3412)
```

Declarations: [`clz`](#clz) · [`ctz`](#ctz) · [`popcount`](#popcount) · [`rotl`](#rotl) · [`rotr`](#rotr) · [`bswap`](#bswap) · [`is_unsigned`](#is_unsigned)

## `clz`

```w
pub clz :: fn(x: $T) -> int  requires is_unsigned(T)
```

Returns the number of zero bits above the highest one bit of x (W for
0).

Pure.

## `ctz`

```w
pub ctz :: fn(x: $T) -> int  requires is_unsigned(T)
```

Returns the number of zero bits below the lowest one bit of x (W for
0).

Pure.

## `popcount`

```w
pub popcount :: fn(x: $T) -> int  requires is_unsigned(T)
```

Returns the number of one bits of x.

Pure.

## `rotl`

```w
pub rotl :: fn(x: $T, k: int) -> T  requires is_unsigned(T)
```

Returns x rotated left by k bits; k may be any int (it is taken modulo
W, so a negative k rotates right).

Pure.

## `rotr`

```w
pub rotr :: fn(x: $T, k: int) -> T  requires is_unsigned(T)
```

Returns x rotated right by k bits: rotl(x, -k).

Pure.

## `bswap`

```w
pub bswap :: fn(x: $T) -> T  requires is_unsigned(T)
```

Returns x with its bytes in reverse order (x itself for u8).

Pure.

## `is_unsigned`

```w
pub is_unsigned :: fn($T: type) -> bool
```

Reports whether T is an unsigned integer type: the constraint of every
function here.

