// parse.w: numbers from text (spec std.str.parse).
flt :: import "std/rt/flt"

// The value of the digit c in base 36 (0-9, then a-z or A-Z), or 99.
digit_value :: fn(c: u8) -> u64 {
    if c >= '0' && c <= '9' { return cast(u64, c - '0') }
    if c >= 'a' && c <= 'z' { return cast(u64, c - 'a') + 10 }
    if c >= 'A' && c <= 'Z' { return cast(u64, c - 'A') + 10 }
    return 99
}

// The digits of s from byte i on, in base, as a u64 of at most limit
// (error offsets are those of s).
parse_digits :: fn(s: string, i: int, base: int, limit: u64) -> (u64, Error(Detail)) {
    if i == len(s) { return _, InvalidData, Detail.{ offset = i, expected = "a digit" } }
    b := cast(u64, base)
    v: u64 = 0
    for k in i..len(s) {
        d := digit_value(s[k])
        if d >= b && k == i { return _, InvalidData, Detail.{ offset = k, expected = "a digit" } }
        if d >= b { return _, InvalidData, Detail.{ offset = k, expected = "a digit or the end" } }
        if v > (limit - d) / b { return _, LimitExceeded, Detail.{ offset = k } }
        v = v * b + d
    }
    return v, ok
}

// Returns the value of s, digits in base 2 to 36 (0-9, then letters of
// either case) after an optional sign "+" or "-", as an i64.
//
// There is no prefix ("0x") and no "_". Errors: `InvalidData` at the
// first byte that does not belong (at len(s) if s ends before a digit);
// `LimitExceeded` at the digit at which the value leaves the range of
// i64.
//
// Pure.
pub parse_int :: fn(s: string, base: int) -> (i64, Error(Detail))
    requires base >= 2 && base <= 36
{
    i := 0
    neg := false
    if len(s) > 0 && (s[0] == '+' || s[0] == '-') {
        neg = s[0] == '-'
        i = 1
    }
    limit: u64 = 0x7FFF_FFFF_FFFF_FFFF
    if neg { limit += 1 }
    v := parse_digits(s, i, base, limit) else return
    if neg && v > 0 { return -cast(i64, v - 1) - 1, ok }     // -2^63 has no positive i64
    return cast(i64, v), ok
}

// Returns the value of s, digits in base 2 to 36 (0-9, then letters of
// either case), as a u64.
//
// There is no sign, no prefix and no "_". Errors: `InvalidData` at the
// first byte that is not a digit (at 0 if s is empty); `LimitExceeded` at
// the digit at which the value exceeds the range of u64.
//
// Pure.
pub parse_uint :: fn(s: string, base: int) -> (u64, Error(Detail))
    requires base >= 2 && base <= 36
{
    return parse_digits(s, 0, base, 0xFFFF_FFFF_FFFF_FFFF)
}

// Returns the f64 nearest to the decimal number s, ties to even: exactly
// the value of the same text as a W float literal (spec
// std.str.parse_float).
//
// The syntax is an optional sign "+" or "-", then digits with an optional
// "." (digits on at least one side), then an optional exponent "e" or "E"
// with an optional sign and digits; or "inf" or "nan" after the optional
// sign. This reads every output of `fmt.write_float` back exactly. A
// value too small for a subnormal is a zero of the sign. Errors:
// `InvalidData` at the first byte that does not belong (at len(s) if the
// text ends too early); `LimitExceeded` (at 0) if the value rounds to an
// infinity.
pub parse_float :: fn(s: string) -> (f64, Error(Detail)) {
    i := 0
    neg := false
    if len(s) > 0 && (s[0] == '+' || s[0] == '-') {
        neg = s[0] == '-'
        i = 1
    }
    rest := s[i..]
    if rest == "inf" {
        if neg { return -1.0 / 0.0, ok }
        return 1.0 / 0.0, ok
    }
    if rest == "nan" { return 0.0 / 0.0, ok }
    start := i
    digits := 0
    while i < len(s) && s[i] >= '0' && s[i] <= '9' {
        i += 1
        digits += 1
    }
    if i < len(s) && s[i] == '.' {
        i += 1
        while i < len(s) && s[i] >= '0' && s[i] <= '9' {
            i += 1
            digits += 1
        }
    }
    if digits == 0 { return _, InvalidData, Detail.{ offset = i, expected = "a digit" } }
    if i < len(s) && (s[i] == 'e' || s[i] == 'E') {
        i += 1
        if i < len(s) && (s[i] == '+' || s[i] == '-') { i += 1 }
        if i == len(s) || s[i] < '0' || s[i] > '9' { return _, InvalidData, Detail.{ offset = i, expected = "a digit" } }
        while i < len(s) && s[i] >= '0' && s[i] <= '9' { i += 1 }
    }
    if i < len(s) { return _, InvalidData, Detail.{ offset = i } }
    lit: []u8
    unsafe { lit = raw.make_slice(u8, raw.string_block(s), len(s)) }    // read only
    x, fits := flt.float_literal(lit[start..], 64)
    if !fits { return _, LimitExceeded, Detail.{ offset = 0 } }
    if neg { return -x, ok }
    return x, ok
}
