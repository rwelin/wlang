# std/hash

Non-cryptographic hashes and checksums. Each is a specified
function of its input, the same on every backend and in every run:
FNV-1a, xxHash64 and SipHash-2-4 for hashing, CRC-32, CRC-32C and
Adler-32 as checksums. They take any bytes-like input (`[]u8`, `string` or `bytes`,
`bin.is_bytes`). The checksums can be computed in pieces: `_update`
continues from the value of the bytes before.

Not for security: none of these resists a deliberate attacker, except
that SipHash with a secret key makes hash flooding impractical.

```w
assert(hash.crc32("123456789") == 0xCBF43926)
assert(hash.xxh64("abc", 0) == 0x44BC2CF5AD770999)
assert(hash.fnv1a64(cast(bytes, "a")) == 0xaf63dc4c8601ec8c)
```

Declarations: [`fnv1a64`](#fnv1a64) · [`crc32`](#crc32) · [`crc32_update`](#crc32_update) · [`crc32c`](#crc32c) · [`crc32c_update`](#crc32c_update) · [`adler32`](#adler32) · [`adler32_update`](#adler32_update) · [`xxh64`](#xxh64) · [`siphash`](#siphash)

## `fnv1a64`

```w
pub fnv1a64 :: fn(b: $B) -> u64  requires bin.is_bytes(B)
```

Returns the 64-bit FNV-1a hash of b.

Cost: instantiates one function per input type. Pure.

## `crc32`

```w
pub crc32 :: fn(b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the CRC-32 of b (IEEE 802.3, as zlib, gzip and PNG use it):
crc32("123456789") is 0xCBF43926.

Cost: instantiates one function per input type. Pure.

## `crc32_update`

```w
pub crc32_update :: fn(crc: u32, b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the CRC-32 of the bytes whose CRC-32 is crc followed by b: the
CRC-32 of a stream is crc32_update(… crc32_update(0, b0) …, bn).

Pure.

Example:

```w
// the CRC of a stream, piece by piece
crc: u32 = 0
crc = hash.crc32_update(crc, "12345")
crc = hash.crc32_update(crc, "6789")
assert(crc == hash.crc32("123456789"))
```

## `crc32c`

```w
pub crc32c :: fn(b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the CRC-32C of b (Castagnoli, as iSCSI, ext4 and SSE4.2 use
it): crc32c("123456789") is 0xE3069283.

Pure.

## `crc32c_update`

```w
pub crc32c_update :: fn(crc: u32, b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the CRC-32C of the bytes whose CRC-32C is crc followed by b.

Pure.

## `adler32`

```w
pub adler32 :: fn(b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the Adler-32 checksum of b (RFC 1950, as zlib uses it).

Pure.

## `adler32_update`

```w
pub adler32_update :: fn(adler: u32, b: $B) -> u32  requires bin.is_bytes(B)
```

Returns the Adler-32 of the bytes whose Adler-32 is adler followed by b;
the Adler-32 of no bytes is 1.

Pure.

## `xxh64`

```w
pub xxh64 :: fn(b: $B, seed: u64) -> u64  requires bin.is_bytes(B)
```

Returns the 64-bit xxHash (XXH64) of b with the given seed:
xxh64("abc", 0) is 0x44BC2CF5AD770999.

Cost: O(len(b)); instantiates one function per input type. Pure.

## `siphash`

```w
pub siphash :: fn(k0: u64, k1: u64, b: $B) -> u64  requires bin.is_bytes(B)
```

Returns the SipHash-2-4 of b under the 128-bit key k0, k1 (the key's
bytes 0-7 and 8-15, little-endian), as the reference implementation
computes it.

With a key the attacker does not know, an attacker cannot choose
inputs that collide, so a table keyed with a random key resists hash
flooding. Cost: instantiates one function per input type. Pure.

Example:

```w
// a secret key (from a random source in a real program)
k0: u64 = 0x0706050403020100
k1: u64 = 0x0F0E0D0C0B0A0908
assert(hash.siphash(k0, k1, "") == 0x726fdb47dd0e0e31)
```

