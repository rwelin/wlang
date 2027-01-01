// std/random: random numbers. The `Random` capability (`sys.random`)
// gives random bytes from the system (`fill`, `bits64`); a `Gen` is a
// fast deterministic generator (xoshiro256**, seeded by splitmix64) for
// everything that needs many numbers or the same numbers again: seed it
// with `gen(seed)` for reproducible runs, or with `gen_from(r)` from the
// system. `gen_random` turns a `Gen` into a `Random`, for tests.
//
// Errors: the `Random`'s (`IoFailure` from the system's source,
// `Unsupported` from `unsupported`).
core :: import "std/core"
bin  :: import "std/bin"
bits :: import "std/bits"

// The random-bytes capability (`core.Random`).
pub Random :: core.Random
// The error of `unsupported`'s fill.
pub Unsupported :: core.Unsupported

// Fills buf with random bytes from r.
//
// Errors: r's.
pub fill :: fn(r: *Random, buf: []u8) -> Error { return r.fill(r.data, buf) }

// Returns 64 random bits from r.
//
// Errors: r's.
pub bits64 :: fn(r: *Random) -> (u64, Error) {
    b: [8]u8
    r.fill(r.data, b[..]) else return
    return bin.le_u64(b[..], 0), ok
}

// Returns a Random whose fill fails with `Unsupported`. data is its
// `data` (std.cap.unsupported).
pub unsupported :: fn(data: any) -> Random { return Random.{ data = data, fill = no_fill } }

no_fill :: fn(data: any, buf: []u8) -> Error { return Unsupported }

// A deterministic generator: xoshiro256** (Blackman and Vigna). Plain
// data: a copy continues the same sequence independently. The zero value
// is valid and behaves as `gen(0)`.
pub Gen :: struct {
    s:      [4]u64
    seeded: bool
}

// Returns the generator for seed: its state is four outputs of
// splitmix64 started at seed.
//
// Pure.
pub gen :: fn(seed: u64) -> Gen {
    g := Gen.{ seeded = true }
    x := seed
    for i in 0..4 { g.s[i] = splitmix(&x) }
    return g
}

// Returns a generator seeded with 64 random bits from r.
//
// Errors: r's.
pub gen_from :: fn(r: *Random) -> (Gen, Error) {
    seed := bits64(r) else return
    return gen(seed), ok
}

// The next number of splitmix64 with state x. Twins: std/rt/sys.w and
// compiler/src/interp/host.w (the test System's random), which cannot
// import this module.
splitmix :: fn(x: *u64) -> u64 {
    x.* +%= 0x9E37_79B9_7F4A_7C15
    z := x.*
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
}

// Returns the next 64 bits of g.
pub next :: fn(g: *Gen) -> u64 {
    if !g.seeded { g.* = gen(0) }
    s := &g.s
    r := bits.rotl(s[1] *% 5, 7) *% 9
    t := s[1] << 17
    s[2] ^= s[0]
    s[3] ^= s[1]
    s[1] ^= s[2]
    s[0] ^= s[3]
    s[2] ^= t
    s[3] = bits.rotl(s[3], 45)
    return r
}

// Returns a number in 0…n-1, every one equally likely (rejection of the
// few values that would bias `% n`).
pub below :: fn(g: *Gen, n: u64) -> (res: u64)
    requires n > 0
    ensures res < n
{
    least := (0 -% n) % n
    while true {
        x := next(g)
        if x >= least { return x % n }
    }
    return 0
}

// Returns a number in lo…hi-1, every one equally likely.
pub range :: fn(g: *Gen, lo: i64, hi: i64) -> (res: i64)
    requires lo < hi
    ensures res >= lo && res < hi
{
    span := bitcast(u64, hi) -% bitcast(u64, lo)
    return bitcast(i64, bitcast(u64, lo) +% below(g, span))
}

// Returns a number in [0, 1): a multiple of 2⁻⁵³, every one equally likely.
pub float01 :: fn(g: *Gen) -> (res: f64)
    ensures res >= 0.0 && res < 1.0
{
    return cast(f64, next(g) >> 11) * (1.0 / 9007199254740992.0)
}

// Puts xs in a random order, every order equally likely (Fisher–Yates).
//
// Cost: instantiates 1 function per T.
pub shuffle :: fn(g: *Gen, xs: []$T) {
    i := len(xs) - 1
    while i > 0 {
        j := cast(int, below(g, cast(u64, i + 1)))
        x := xs[i]
        xs[i] = xs[j]
        xs[j] = x
        i -= 1
    }
}

// Returns a Random whose bytes are g's numbers (little-endian, eight
// bytes per number, the rest of the last one dropped): a deterministic
// source for tests and reproducible runs.
//
// g must outlive it.
pub gen_random :: fn(g: *Gen) -> Random { return Random.{ data = to_any(g), fill = gen_fill } }

gen_fill :: fn(data: any, buf: []u8) -> Error {
    g := from_any(Gen, data)
    x: u64 = 0
    for i in 0..len(buf) {
        if i % 8 == 0 { x = next(g) }
        buf[i] = truncate(u8, x >> cast(u64, 8 * (i % 8)))
    }
    return ok
}
