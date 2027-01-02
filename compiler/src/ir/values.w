// values.w: the value table of std/rt/value (spec trap.format.values):
// for each type id, a node that describes how a value of the type is
// written, and the nodes of the parts of aggregates, whether or not the
// parts' types have ids.  The code generators build it after the
// functions to emit are known and put it in the static data, where the
// runtime finds it (`value_words`, `value_names`); the interpreter builds
// it when the program first asks (interp/intrin.w).  The layout is
// std/rt/value's (its K_* constants, the same numbers as VK_* here).
intern :: import "intern"

VK_INT    : u32 : 1
VK_FLOAT  : u32 : 2
VK_BOOL   : u32 : 3
VK_RUNE   : u32 : 4
VK_STRING : u32 : 5
VK_ERROR  : u32 : 6
VK_ENUM   : u32 : 7
VK_OPT    : u32 : 8
VK_ARRAY  : u32 : 9
VK_SLICE  : u32 : 10
VK_STRUCT : u32 : 11
VK_UNION  : u32 : 12
VK_NAMED  : u32 : 13

pub Values :: struct {
    pub words: vec.Vec(u32)     // [N, the node of each type id 0..N-1, the nodes…]
    pub names: vec.Vec(u8)
    memo:  vec.Vec(u32)         // per type: its node (0: not yet)
    tt:    *types.Table
    nm:    *intern.Interner
    a:     *Allocator
}

// A table with roots for the type ids 0 .. n-1, all 0 (not described).
pub values_init :: fn(a: *Allocator, tt: *types.Table, nm: *intern.Interner, n: int) -> Values {
    v := Values.{ tt = tt, nm = nm, a = a }
    vec.push(&v.words, a, cast(u32, n))
    for i in 0..n { vec.push(&v.words, a, 0) }
    return v
}

pub values_release :: fn(v: *Values) {
    vec.free(&v.words, v.a)
    vec.free(&v.names, v.a)
    vec.free(&v.memo, v.a)
}

// Describes type t as the root of type id tid.
pub value_root :: fn(v: *Values, tid: u32, t: u32) {
    if t == 0 || cast(int, tid) + 1 >= v.words.n { return }
    k := value_node(v, t)
    v.words.items[cast(int, tid) + 1] = k
}

// The node of type t, made on first use.
pub value_node :: fn(v: *Values, t: u32) -> u32 {
    while v.memo.n <= cast(int, t) { vec.push(&v.memo, v.a, 0) }
    if v.memo.items[cast(int, t)] != 0 { return v.memo.items[cast(int, t)] }
    tt := v.tt
    bt := types.base(tt, t)
    kd := types.kind(tt, bt)
    if bt != t && !described(kd) && !scalar(kd) { return named(v, t) }
    if bt != t {
        k := value_node(v, bt)
        v.memo.items[cast(int, t)] = k
        return k
    }
    switch kd {
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64:
        return leaf(v, t, VK_INT | int_x(tt, t) << 8)
    case .f32: return leaf(v, t, VK_FLOAT | 4 << 8)
    case .f64: return leaf(v, t, VK_FLOAT | 8 << 8)
    case .boolean: return leaf(v, t, VK_BOOL)
    case .rune: return leaf(v, t, VK_RUNE)
    case .string: return leaf(v, t, VK_STRING)
    case .error_val: return leaf(v, t, VK_ERROR)
    case .enum_t:
        n := types.count(tt, t)
        k := reserve(v, t, VK_ENUM | int_x(tt, t) << 8, 1 + 4 * n)
        v.words.items[k + 1] = cast(u32, n)
        for i in 0..n {
            mb := types.member(tt, t, i).*
            e := k + 2 + 4 * i
            x := norm_bits(tt, t, mb.value)
            v.words.items[e] = truncate(u32, x)
            v.words.items[e + 1] = truncate(u32, x >> 32)
            name_at(v, e + 2, intern.name(v.nm, mb.name))
        }
        return cast(u32, k)
    case .opt:
        e := types.get(tt, t).elem
        sz := size(tt, e)
        if !fits(sz) { return named(v, t) }
        k := reserve(v, t, VK_OPT | cast(u32, types.niche(tt, t)) << 8, 2)
        v.words.items[k + 2] = cast(u32, sz)
        nd := value_node(v, e)
        v.words.items[k + 1] = nd
        return cast(u32, k)
    case .array, .slice:
        e := types.get(tt, t).elem
        sz := size(tt, e)
        n := types.get(tt, t).len
        if !fits(sz) || kd == .array && !fits(n) { return named(v, t) }
        if kd == .slice {
            k := reserve(v, t, VK_SLICE, 2)
            v.words.items[k + 2] = cast(u32, sz)
            nd := value_node(v, e)
            v.words.items[k + 1] = nd
            return cast(u32, k)
        }
        k := reserve(v, t, VK_ARRAY, 3)
        v.words.items[k + 1] = cast(u32, n)
        v.words.items[k + 3] = cast(u32, sz)
        nd := value_node(v, e)
        v.words.items[k + 2] = nd
        return cast(u32, k)
    case .struct_t:
        n := types.count(tt, t)
        for i in 0..n {
            if !fits(types.field(tt, t, i).off) { return named(v, t) }
        }
        k := reserve(v, t, VK_STRUCT, 1 + 4 * n)
        v.words.items[k + 1] = cast(u32, n)
        for i in 0..n {
            fd := types.field(tt, t, i).*
            f := k + 2 + 4 * i
            name_at(v, f, intern.name(v.nm, fd.name))
            v.words.items[f + 2] = cast(u32, fd.off)
            nd := value_node(v, fd.ty)
            v.words.items[f + 3] = nd
        }
        return cast(u32, k)
    case .union_t:
        n := types.count(tt, t)
        k := reserve(v, t, VK_UNION | cast(u32, union_tag_size(tt, t)) << 8, 2 + 3 * n)
        v.words.items[k + 1] = cast(u32, n)
        v.words.items[k + 2] = cast(u32, union_payload_off(tt, t))
        for i in 0..n {
            vr := types.variant(tt, t, i).*
            e := k + 3 + 3 * i
            name_at(v, e, intern.name(v.nm, vr.name))
            if vr.ty != 0 {
                nd := value_node(v, vr.ty)
                v.words.items[e + 2] = nd
            }
        }
        return cast(u32, k)
    else:
        return named(v, t)
    }
}

// Is a value of kind k described by its parts (not by a type name)?
pub described :: fn(k: types.Kind) -> bool {
    switch k {
    case .enum_t, .opt, .array, .slice, .struct_t, .union_t: return true
    else: return false
    }
}

scalar :: fn(k: types.Kind) -> bool {
    switch k {
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .f32, .f64, .boolean, .rune, .string, .error_val: return true
    else: return false
    }
}

// size | signed << 4 of the integer or enum type t.
int_x :: fn(tt: *types.Table, t: u32) -> u32 {
    x := cast(u32, int_bits(tt, t) / 8)
    if int_signed(tt, t) { x |= 16 }
    return x
}

fits :: fn(x: i64) -> bool { return x >= 0 && x <= 0xFFFF_FFFF }

// A node of n words after the kind word k, remembered as t's.
reserve :: fn(v: *Values, t: u32, k: u32, n: int) -> int {
    at := v.words.n
    vec.push(&v.words, v.a, k)
    for i in 0..n { vec.push(&v.words, v.a, 0) }
    v.memo.items[cast(int, t)] = cast(u32, at)
    return at
}

leaf :: fn(v: *Values, t: u32, k: u32) -> u32 { return cast(u32, reserve(v, t, k, 0)) }

// The node "<" name of t ">".
named :: fn(v: *Values, t: u32) -> u32 {
    k := reserve(v, t, VK_NAMED, 2)
    nm := types.name(v.tt, t, v.a)
    name_at(v, k + 1, nm)
    str.free(v.a, nm)
    return cast(u32, k)
}

// Stores name s at words[i], words[i + 1] (offset, length in names).
name_at :: fn(v: *Values, i: int, s: string) {
    v.words.items[i] = cast(u32, v.names.n)
    v.words.items[i + 1] = cast(u32, len(s))
    vec.push_str(&v.names, v.a, s)
}

// Appends the words w to the static data, 4-aligned; their offset.
pub data_words :: fn(m: *Module, w: []u32) -> u32 {
    if m.data.n == 0 { vec.push(&m.data, m.a, 0) }   // offset 0 stays the empty string
    while m.data.n % 4 != 0 { vec.push(&m.data, m.a, 0) }
    off := m.data.n
    for x in w {
        for k in 0..4 { vec.push(&m.data, m.a, truncate(u8, x >> cast(u32, 8 * k))) }
    }
    return cast(u32, off)
}

// Does writing a value of type t need the value table (std/rt/value)?
pub value_needed :: fn(tt: *types.Table, t: u32) -> bool {
    if t == 0 { return false }
    bt := types.base(tt, t)
    return described(types.kind(tt, bt)) || bt != t && scalar(types.kind(tt, bt))
}
