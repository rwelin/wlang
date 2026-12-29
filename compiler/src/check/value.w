// check/value.w: compile-time values (spec §13.2, §13.3) and the folding of
// comptime-known expressions with runtime semantics (ct.known.fold).
//
// A value is an id into `Checker.vals` (0: not comptime-known; V_DEFER: a
// comptime-known value that milestone 6b cannot compute because it needs
// compile-time execution — calls of functions, `#run` —, see README).
// Integers are stored as 64-bit patterns normalised to their type: signed
// types sign-extended, unsigned zero-extended.  Floats are f64 bits (f32
// values rounded to f32 first).  Strings are spans of `vbytes`; aggregates
// list their element values in `velems`.

pub VK :: enum u8 {
    none_       // (unused id 0)
    defer_      // V_DEFER
    int_        // integers, runes, enums (bits), bool (0/1)
    float_
    str_        // a = start in vbytes, b = length
    type_       // bits = type id
    fn_         // bits = function index
    err_        // bits = error symbol id (0: ok)
    opt_none    // none of an optional type
    opt_some    // a = payload value
    agg         // array or struct: a = start in velems, b = count
    union_      // bits = variant index, a = payload value (0: none)
}

pub V_DEFER : u32 : 1

pub Val :: struct {
    pub kind: VK
    pub ty:   u32
    pub bits: u64
    pub a:    u32
    pub b:    u32
}

// The trap conditions of folding (E0441-E0444).
pub Trap :: enum u8 { none_; overflow; division; shift; bounds; cast; other }

trap_code :: fn(t: Trap) -> int {
    switch t {
    case .overflow, .division, .shift: return 441
    case .bounds: return 442
    case .cast: return 443
    else: return 444
    }
}

new_val :: fn(c: *Checker, v: Val) -> u32 {
    vec.push(&c.vals, c.a, v)
    return cast(u32, c.vals.n - 1)
}

pub int_val :: fn(c: *Checker, ty: u32, bits: u64) -> u32 {
    return new_val(c, Val.{ kind = .int_, ty = ty, bits = bits })
}

float_val :: fn(c: *Checker, ty: u32, x: f64) -> u32 {
    y := x
    if types.kind(&c.tt, types.base(&c.tt, ty)) == .f32 { y = cast(f64, cast(f32, x)) }
    return new_val(c, Val.{ kind = .float_, ty = ty, bits = bitcast(u64, y) })
}

bool_val :: fn(c: *Checker, b: bool) -> u32 {
    if b { return c.v_true }
    return c.v_false
}

type_val :: fn(c: *Checker, t: u32) -> u32 {
    return new_val(c, Val.{ kind = .type_, ty = types.T_TYPE, bits = cast(u64, t) })
}

str_val :: fn(c: *Checker, s: string) -> u32 {
    start := c.vbytes.n
    for i in 0..len(s) { vec.push(&c.vbytes, c.a, s[i]) }
    return new_val(c, Val.{ kind = .str_, ty = types.T_STRING, a = cast(u32, start), b = cast(u32, len(s)) })
}

pub val_str :: fn(c: *Checker, v: u32) -> []u8 {
    x := c.vals.items[v]
    return c.vbytes.items[cast(int, x.a)..cast(int, x.a + x.b)]
}

known :: fn(v: u32) -> bool { return v > V_DEFER }

// Normalises the 64-bit pattern x to integer kind k: keeps the low bits
// and sign-extends (signed) or zero-extends (unsigned).
norm :: fn(k: types.Kind, x: u64) -> u64 {
    w := types.bits(k)
    if w == 64 { return x }
    m := (cast(u64, 1) << cast(u64, w)) - 1
    v := x & m
    if types.is_signed_kind(k) && (v >> cast(u64, w - 1)) & 1 == 1 { v |= ~m }
    return v
}

// Is the normalised pattern x a value of kind k?  (x is the exact result of
// an operation done in 64 bits, already known not to overflow 64 bits.)
fits :: fn(k: types.Kind, x: u64) -> bool { return norm(k, x) == x }

// The integer kind a value of type ty is computed in (enums: the backing
// type; rune: u32; bool: u8).
int_kind :: fn(c: *Checker, ty: u32) -> types.Kind {
    b := types.base(&c.tt, ty)
    k := types.kind(&c.tt, b)
    if k == .enum_t { return types.kind(&c.tt, types.base(&c.tt, types.get(&c.tt, b).elem)) }
    if k == .rune { return .u32 }
    if k == .boolean { return .u8 }
    return k
}

// Binary integer operation in kind k; returns the normalised result and a trap.
pub int_binop :: fn(k: types.Kind, op: lex.Tok, x: u64, y: u64) -> (u64, Trap) {
    signed := types.is_signed_kind(k)
    w := types.bits(k)
    switch op {
    case .plus, .plus_assign:
        if signed {
            r, ok1 := add_checked(bitcast(i64, x), bitcast(i64, y))
            if !ok1 || !fits(k, bitcast(u64, r)) { return 0, .overflow }
            return bitcast(u64, r), .none_
        }
        r, ok1 := add_checked(x, y)
        if !ok1 || !fits(k, r) { return 0, .overflow }
        return r, .none_
    case .minus, .minus_assign:
        if signed {
            r, ok1 := sub_checked(bitcast(i64, x), bitcast(i64, y))
            if !ok1 || !fits(k, bitcast(u64, r)) { return 0, .overflow }
            return bitcast(u64, r), .none_
        }
        if y > x { return 0, .overflow }
        return x - y, .none_
    case .star, .star_assign:
        if signed {
            r, ok1 := mul_checked(bitcast(i64, x), bitcast(i64, y))
            if !ok1 || !fits(k, bitcast(u64, r)) { return 0, .overflow }
            return bitcast(u64, r), .none_
        }
        r, ok1 := mul_checked(x, y)
        if !ok1 || !fits(k, r) { return 0, .overflow }
        return r, .none_
    case .slash, .slash_assign, .percent, .percent_assign:
        if y == 0 { return 0, .division }
        is_div := op == .slash || op == .slash_assign
        if signed {
            a := bitcast(i64, x)
            b := bitcast(i64, y)
            mn := bitcast(i64, norm(k, cast(u64, 1) << cast(u64, w - 1)))
            if a == mn && b == -1 { return 0, .division }
            if is_div { return bitcast(u64, a / b), .none_ }
            return bitcast(u64, a % b), .none_
        }
        if is_div { return x / y, .none_ }
        return x % y, .none_
    case .plus_wrap, .plus_wrap_assign: return norm(k, x +% y), .none_
    case .minus_wrap, .minus_wrap_assign: return norm(k, x -% y), .none_
    case .star_wrap, .star_wrap_assign: return norm(k, x *% y), .none_
    case .amp, .amp_assign: return norm(k, x & y), .none_
    case .pipe, .pipe_assign: return norm(k, x | y), .none_
    case .caret, .caret_assign: return norm(k, x ^ y), .none_
    else:
        return 0, .other
    }
}

// Shift x (kind k) by the count n (a value of a signed or unsigned kind nk).
pub int_shift :: fn(k: types.Kind, left: bool, x: u64, nk: types.Kind, n: u64) -> (u64, Trap) {
    w := types.bits(k)
    if types.is_signed_kind(nk) && bitcast(i64, n) < 0 { return 0, .shift }
    if n >= cast(u64, w) { return 0, .shift }
    if left { return norm(k, x << n), .none_ }
    if types.is_signed_kind(k) { return bitcast(u64, bitcast(i64, x) >> n), .none_ }
    return x >> n, .none_
}

pub int_cmp :: fn(k: types.Kind, op: lex.Tok, x: u64, y: u64) -> bool {
    lt := x < y
    if types.is_signed_kind(k) { lt = bitcast(i64, x) < bitcast(i64, y) }
    switch op {
    case .eq: return x == y
    case .ne: return x != y
    case .lt: return lt
    case .le: return lt || x == y
    case .gt: return !lt && x != y
    case .ge: return !lt
    else: return false
    }
}

pub float_binop :: fn(op: lex.Tok, x: f64, y: f64) -> f64 {
    switch op {
    case .plus, .plus_assign: return x + y
    case .minus, .minus_assign: return x - y
    case .star, .star_assign: return x * y
    case .slash, .slash_assign: return x / y
    else: return 0.0
    }
}

pub float_cmp :: fn(op: lex.Tok, x: f64, y: f64) -> bool {
    switch op {
    case .eq: return x == y
    case .ne: return x != y
    case .lt: return x < y
    case .le: return x <= y
    case .gt: return x > y
    case .ge: return x >= y
    else: return false
    }
}

// The value of a decimal float literal (spec §2.9).  Milestone 6b does
// not round correctly in every case (it is used only for folding, e.g. the
// range checks of casts); 6c replaces it with a correctly rounded parse
// before values reach the program (see README).
pub parse_float :: fn(b: []u8) -> f64 {
    mant: u64 = 0
    digits := 0
    exp := 0
    i := 0
    n := len(b)
    dot := false
    while i < n {
        ch := b[i]
        if ch == '_' {
            i += 1
            continue
        }
        if ch == '.' {
            dot = true
            i += 1
            continue
        }
        if ch < '0' || ch > '9' { break }
        if digits < 19 {
            mant = mant * 10 + cast(u64, ch - '0')
            if mant != 0 { digits += 1 }
            if dot { exp -= 1 }
        } else if !dot {
            exp += 1
        }
        i += 1
    }
    if i < n && (b[i] == 'e' || b[i] == 'E') {
        i += 1
        neg := false
        if i < n && (b[i] == '+' || b[i] == '-') {
            neg = b[i] == '-'
            i += 1
        }
        e := 0
        while i < n {
            ch := b[i]
            if ch == '_' {
                i += 1
                continue
            }
            if e < 100000 { e = e * 10 + cast(int, ch - '0') }
            i += 1
        }
        if neg { e = -e }
        exp += e
    }
    x := cast(f64, mant)
    if x == 0.0 { return 0.0 }
    // scale by 10^exp in two steps to limit rounding error
    p := 1.0
    k := exp
    if k < 0 { k = -k }
    if k > 400 { k = 400 }
    base := 10.0
    while k > 0 {
        if k & 1 == 1 { p *= base }
        base *= base
        k >>= 1
    }
    if exp < 0 { return x / p }
    return x * p
}

// Is the f64 x exactly representable as a value of float kind k?
float_exact :: fn(k: types.Kind, x: f64) -> bool {
    if k == .f64 { return true }
    return cast(f64, cast(f32, x)) == x
}
