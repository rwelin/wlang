// std/hash: non-cryptographic hashes and checksums. Each is a specified
// function of its input, the same on every backend and in every run:
// FNV-1a, xxHash64 and SipHash-2-4 for hashing, CRC-32, CRC-32C and
// Adler-32 as checksums. They take any bytes-like input (`[]u8`, `string` or `bytes`,
// `bin.is_bytes`). The checksums can be computed in pieces: `_update`
// continues from the value of the bytes before.
//
// Not for security: none of these resists a deliberate attacker, except
// that SipHash with a secret key makes hash flooding impractical.
bin :: import "std/bin"
bits :: import "std/bits"

// Returns the 64-bit FNV-1a hash of b.
//
// Cost: instantiates one function per input type. Pure.
pub fnv1a64 :: fn(b: $B) -> u64  requires bin.is_bytes(B) {
    h: u64 = 0xcbf2_9ce4_8422_2325
    for i in 0..len(b) { h = (h ^ cast(u64, b[i])) *% 0x100_0000_01b3 }
    return h
}

// The table of a reflected CRC-32 with polynomial poly.
crc_table :: fn(poly: u32) -> [256]u32 {
    t: [256]u32
    for i in 0..256 {
        c := cast(u32, i)
        for k in 0..8 {
            if c & 1 == 1 { c = (c >> 1) ^ poly } else { c >>= 1 }
        }
        t[i] = c
    }
    return t
}

CRC32_TABLE :: #run crc_table(0xEDB8_8320)
CRC32C_TABLE :: #run crc_table(0x82F6_3B78)

// Returns the CRC-32 of b (IEEE 802.3, as zlib, gzip and PNG use it):
// crc32("123456789") is 0xCBF43926.
//
// Cost: instantiates one function per input type. Pure.
pub crc32 :: fn(b: $B) -> u32  requires bin.is_bytes(B) { return crc32_update(0, b) }

// Returns the CRC-32 of the bytes whose CRC-32 is crc followed by b: the
// CRC-32 of a stream is crc32_update(… crc32_update(0, b0) …, bn).
//
// Pure.
pub crc32_update :: fn(crc: u32, b: $B) -> u32  requires bin.is_bytes(B) {
    c := ~crc
    for i in 0..len(b) { c = CRC32_TABLE[cast(int, (c ^ cast(u32, b[i])) & 0xFF)] ^ (c >> 8) }
    return ~c
}

// Returns the CRC-32C of b (Castagnoli, as iSCSI, ext4 and SSE4.2 use
// it): crc32c("123456789") is 0xE3069283.
//
// Pure.
pub crc32c :: fn(b: $B) -> u32  requires bin.is_bytes(B) { return crc32c_update(0, b) }

// Returns the CRC-32C of the bytes whose CRC-32C is crc followed by b.
//
// Pure.
pub crc32c_update :: fn(crc: u32, b: $B) -> u32  requires bin.is_bytes(B) {
    c := ~crc
    for i in 0..len(b) { c = CRC32C_TABLE[cast(int, (c ^ cast(u32, b[i])) & 0xFF)] ^ (c >> 8) }
    return ~c
}

// Returns the Adler-32 checksum of b (RFC 1950, as zlib uses it).
//
// Pure.
pub adler32 :: fn(b: $B) -> u32  requires bin.is_bytes(B) { return adler32_update(1, b) }

// Returns the Adler-32 of the bytes whose Adler-32 is adler followed by b;
// the Adler-32 of no bytes is 1.
//
// Pure.
pub adler32_update :: fn(adler: u32, b: $B) -> u32  requires bin.is_bytes(B) {
    s1 := cast(u64, adler & 0xFFFF)
    s2 := cast(u64, adler >> 16)
    i := 0
    while i < len(b) {
        // 5552 bytes keep the sums below 2^32 between reductions (zlib's NMAX)
        end := min(len(b), i + 5552)
        for k in i..end {
            s1 += cast(u64, b[k])
            s2 += s1
        }
        s1 %= 65521
        s2 %= 65521
        i = end
    }
    return truncate(u32, s2 << 16 | s1)
}

P1 : u64 : 0x9E37_79B1_85EB_CA87
P2 : u64 : 0xC2B2_AE3D_27D4_EB4F
P3 : u64 : 0x1656_67B1_9E37_79F9
P4 : u64 : 0x85EB_CA77_C2B2_AE63
P5 : u64 : 0x27D4_EB2F_1656_67C5

xround :: fn(acc: u64, x: u64) -> u64 { return bits.rotl(acc +% x *% P2, 31) *% P1 }

xmerge :: fn(acc: u64, v: u64) -> u64 { return (acc ^ xround(0, v)) *% P1 +% P4 }

// Returns the 64-bit xxHash (XXH64) of b with the given seed:
// xxh64("abc", 0) is 0x44BC2CF5AD770999.
//
// Cost: O(len(b)); instantiates one function per input type. Pure.
pub xxh64 :: fn(b: $B, seed: u64) -> u64  requires bin.is_bytes(B) {
    n := len(b)
    i := 0
    h: u64 = 0
    if n >= 32 {
        v1 := seed +% P1 +% P2
        v2 := seed +% P2
        v3 := seed
        v4 := seed -% P1
        while i + 32 <= n {
            v1 = xround(v1, bin.le_u64(b, i))
            v2 = xround(v2, bin.le_u64(b, i + 8))
            v3 = xround(v3, bin.le_u64(b, i + 16))
            v4 = xround(v4, bin.le_u64(b, i + 24))
            i += 32
        }
        h = bits.rotl(v1, 1) +% bits.rotl(v2, 7) +% bits.rotl(v3, 12) +% bits.rotl(v4, 18)
        h = xmerge(xmerge(xmerge(xmerge(h, v1), v2), v3), v4)
    } else {
        h = seed +% P5
    }
    h +%= cast(u64, n)
    while i + 8 <= n {
        h = bits.rotl(h ^ xround(0, bin.le_u64(b, i)), 27) *% P1 +% P4
        i += 8
    }
    if i + 4 <= n {
        h = bits.rotl(h ^ cast(u64, bin.le_u32(b, i)) *% P1, 23) *% P2 +% P3
        i += 4
    }
    while i < n {
        h = bits.rotl(h ^ cast(u64, b[i]) *% P5, 11) *% P1
        i += 1
    }
    h ^= h >> 33
    h *%= P2
    h ^= h >> 29
    h *%= P3
    return h ^ (h >> 32)
}

// The state of SipHash.
Sip :: struct { v0: u64; v1: u64; v2: u64; v3: u64 }

sip_round :: fn(x: Sip) -> Sip {
    s := x
    s.v0 +%= s.v1
    s.v1 = bits.rotl(s.v1, 13) ^ s.v0
    s.v0 = bits.rotl(s.v0, 32)
    s.v2 +%= s.v3
    s.v3 = bits.rotl(s.v3, 16) ^ s.v2
    s.v0 +%= s.v3
    s.v3 = bits.rotl(s.v3, 21) ^ s.v0
    s.v2 +%= s.v1
    s.v1 = bits.rotl(s.v1, 17) ^ s.v2
    s.v2 = bits.rotl(s.v2, 32)
    return s
}

sip_block :: fn(x: Sip, m: u64) -> Sip {
    s := x
    s.v3 ^= m
    s = sip_round(sip_round(s))
    s.v0 ^= m
    return s
}

// Returns the SipHash-2-4 of b under the 128-bit key k0, k1 (the key's
// bytes 0-7 and 8-15, little-endian), as the reference implementation
// computes it.
//
// With a key the attacker does not know, an attacker cannot choose
// inputs that collide, so a table keyed with a random key resists hash
// flooding. Cost: instantiates one function per input type. Pure.
pub siphash :: fn(k0: u64, k1: u64, b: $B) -> u64  requires bin.is_bytes(B) {
    s := Sip.{ v0 = k0 ^ 0x736f_6d65_7073_6575, v1 = k1 ^ 0x646f_7261_6e64_6f6d,
               v2 = k0 ^ 0x6c79_6765_6e65_7261, v3 = k1 ^ 0x7465_6462_7974_6573 }
    n := len(b)
    i := 0
    while i + 8 <= n {
        s = sip_block(s, bin.le_u64(b, i))
        i += 8
    }
    last := cast(u64, n & 0xFF) << 56
    for k in 0..n - i { last |= cast(u64, b[i + k]) << (8 * k) }
    s = sip_block(s, last)
    s.v2 ^= 0xFF
    s = sip_round(sip_round(sip_round(sip_round(s))))
    return s.v0 ^ s.v1 ^ s.v2 ^ s.v3
}
