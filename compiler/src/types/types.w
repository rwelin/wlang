// types: the type table (spec §5) and layouts (§5.1, §14.2, §14.11).
//
// A type is a u32 id into `Table.types`.  Structural types (`*T`, `[]T`,
// `[N]T`, `?T`, function types; type.identity.structural) are hash-consed:
// building the same structure twice gives the same id, so type identity is
// id equality.  Nominal types (struct, enum, union, distinct;
// type.identity.nominal) get a fresh id at each evaluation of their type
// expression; their members are filled in by the checker once known
// (`define_struct` …), which is what lets `Node :: struct { next: ?*Node }`
// refer to itself.
//
// The predeclared types have fixed ids (T_BOOL …).  Three internal kinds
// never denote a type of the program: `err` (the type of an erroneous
// expression; it is compatible with everything so that one error does not
// cascade), `unknown` (a type that is not known: in a generic's approximate
// signature, a parameter or result type that mentions a generic name) and
// the untyped literal kinds used while typing literals (§7.1).
//
// Layout (size, alignment, zeroability) is computed on demand by `layout`
// and cached; the representation of references is centralised in
// REF_SIZE / SLICE_SIZE / ANY_SIZE (spec mem.ref.layout: 16-byte checked
// references; design.md §15 keeps an 8-byte alternative open).
str :: import "std/str"
vec :: import "vec"

pub Kind :: enum u8 {
    invalid
    err; unknown
    boolean; i8; i16; i32; i64; u8; u16; u32; u64; f32; f64; rune; string; error_val
    rawptr; any; type_val; code_val
    untyped_int; untyped_float; untyped_char; none_val
    ptr; slice; array; opt; func; struct_t; enum_t; union_t; distinct_t
}

// Fixed ids of the predeclared and internal types.
pub T_ERR     : u32 : 1
pub T_UNKNOWN : u32 : 2
pub T_BOOL    : u32 : 3
pub T_I8      : u32 : 4
pub T_I16     : u32 : 5
pub T_I32     : u32 : 6
pub T_I64     : u32 : 7
pub T_U8      : u32 : 8
pub T_U16     : u32 : 9
pub T_U32     : u32 : 10
pub T_U64     : u32 : 11
pub T_F32     : u32 : 12
pub T_F64     : u32 : 13
pub T_RUNE    : u32 : 14
pub T_STRING  : u32 : 15
pub T_ERROR   : u32 : 16
pub T_RAWPTR  : u32 : 17
pub T_ANY     : u32 : 18
pub T_TYPE    : u32 : 19
pub T_UNTYPED_INT   : u32 : 20
pub T_UNTYPED_FLOAT : u32 : 21
pub T_UNTYPED_CHAR  : u32 : 22
pub T_NONE    : u32 : 23
pub T_BYTES   : u32 : 24      // bytes (type.bytes.form): kind string, no UTF-8 invariant
pub T_CODE    : u32 : 25      // code (code.type.def): a handle of the compiler's code store
pub T_INT     : u32 : 7       // int = i64 (type.alias.int)
pub T_UINT    : u32 : 11

// Representation sizes (mem.ref.layout).
pub REF_SIZE   : i64 : 16     // *T: {addr u64, gen u32, hoff u32}
pub SLICE_SIZE : i64 : 24     // []T, string: a reference and len u64
pub ANY_SIZE   : i64 : 24     // any: a reference, tid u32, pad u32
pub FN_SIZE    : i64 : 8

// Type flags.
pub F_UNSAFE   : u8 : 1      // func: unsafe fn
pub F_VARIADIC : u8 : 2      // func: the last parameter is variadic (..T, stored as []T)
pub F_DEFINED  : u8 : 4      // nominal: members filled in
pub F_LAYOUT   : u8 : 8      // layout computed
pub F_BUSY     : u8 : 16     // layout being computed (cycle detection)
pub F_ZEROABLE : u8 : 32     // (valid with F_LAYOUT)
pub F_BAD      : u8 : 64     // definition erroneous, or layout failed

// The variants of the universe union TypeInfo (spec ct.typeinfo), in
// declaration order: the checker declares TypeInfo from INFO_VARIANTS, the
// compile-time interpreter writes its values by these indices.
pub Info :: enum u8 {
    boolean; rune; string; error_value; any_value; raw_pointer; type_value; bytes_value; code_value
    integer; float; array; slice; pointer; optional; record; enumeration; tagged; function; distinct_type
}

pub INFO_VARIANTS :: [20]string.{
    "boolean", "rune", "string", "error_value", "any_value", "raw_pointer", "type_value", "bytes_value",
    "code_value", "integer", "float", "array", "slice", "pointer", "optional", "record", "enumeration",
    "tagged", "function", "distinct_type",
}

// The largest permitted type size (type.size.max): 2^62 bytes, exclusive.
pub MAX_SIZE : i64 : 0x4000_0000_0000_0000

pub Type :: struct {
    pub kind:  Kind
    pub flags: u8
    pub elem:  u32      // ptr, slice, array, opt: element; distinct: base; enum: backing type;
                        // func: the detail type of an error function (spec §10.5), 0 for NoDetail
    pub len:   i64      // array: length
    pub first: u32      // func: index into `lists`; struct/enum/union: first member
    pub count: u32      // struct fields, enum members, union variants
    pub size:  i64
    pub align: i64
    pub module: int     // nominal: the declaring module (-1: predeclared)
    pub name:  string   // nominal: canonical name (type.name.canonical); predeclared: the name
    pub tag:   u32      // union: tag size (1 or 2)
    pub decl:  u32      // nominal: the checker's symbol of the declaring constant (0: anonymous)
}

pub Field :: struct {
    pub name:  u32      // interned name
    pub ty:    u32
    pub off:   i64
    pub is_pub: bool
    pub tok:   u32      // the field's name token (in the defining file)
}

pub Member :: struct {
    pub name:  u32
    pub value: u64      // in the backing type (sign-extended for signed backing types)
    pub tok:   u32
}

pub Variant :: struct {
    pub name: u32
    pub ty:   u32       // payload type, 0 for none
    pub tok:  u32
}

pub Table :: struct {
    pub types:    vec.Vec(Type)
    pub lists:    vec.Vec(u32)      // function signatures: [np, p…, nr, r…]
    pub fields:   vec.Vec(Field)
    pub members:  vec.Vec(Member)
    pub variants: vec.Vec(Variant)
    tab:   []u32                    // hash-consing table of structural types (0: empty)
    used:  int
    a:     *Allocator
}

// bytes has the representation and the kind of string: only the checks
// that depend on UTF-8 (string boundaries, rune iteration) and the
// conversions tell them apart (spec type.bytes.form).
PREDECLARED :: [26]string.{
    "", "<error>", "<unknown>", "bool", "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64",
    "f32", "f64", "rune", "string", "Error", "rawptr", "any", "type",
    "untyped integer", "untyped float", "untyped character", "none", "bytes", "code",
}

PREDECLARED_KINDS :: [26]Kind.{
    .invalid, .err, .unknown, .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64,
    .f32, .f64, .rune, .string, .error_val, .rawptr, .any, .type_val,
    .untyped_int, .untyped_float, .untyped_char, .none_val, .string, .code_val,
}

pub init :: fn(a: *Allocator) -> Table {
    t := Table.{ a = a }
    t.tab = vec.make(u32, a, 1024)
    for i in 0..len(PREDECLARED) {
        k := PREDECLARED_KINDS[i]
        ty := Type.{ kind = k, module = -1, name = PREDECLARED[i] }
        sz, al := prim_layout(k)
        ty.size = sz
        ty.align = al
        ty.flags = F_LAYOUT
        if prim_zeroable(k) { ty.flags |= F_ZEROABLE }
        vec.push(&t.types, a, ty)
    }
    vec.push(&t.lists, a, 0)
    vec.push(&t.fields, a, Field.{})
    vec.push(&t.members, a, Member.{})
    vec.push(&t.variants, a, Variant.{})
    return t
}

pub release :: fn(t: *Table) {
    vec.free(&t.types, t.a)
    vec.free(&t.lists, t.a)
    vec.free(&t.fields, t.a)
    vec.free(&t.members, t.a)
    vec.free(&t.variants, t.a)
    vec.free_slice(t.a, t.tab)
}

prim_layout :: fn(k: Kind) -> (i64, i64) {
    switch k {
    case .boolean, .i8, .u8: return 1, 1
    case .i16, .u16: return 2, 2
    case .i32, .u32, .f32, .rune, .error_val: return 4, 4
    case .type_val, .code_val: return 4, 4     // a type index, a code handle (compile time only, ct.only.types)
    case .i64, .u64, .f64, .rawptr: return 8, 8
    case .string: return SLICE_SIZE, 8
    case .any: return ANY_SIZE, 8
    else: return 0, 1
    }
}

prim_zeroable :: fn(k: Kind) -> bool {
    switch k {
    case .any, .type_val, .invalid: return false
    else: return true
    }
}

pub kind :: fn(t: *Table, id: u32) -> Kind { return t.types.items[id].kind }

pub get :: fn(t: *Table, id: u32) -> *Type { return &t.types.items[id] }

// ---- structural types (hash-consed) --------------------------------------

mix :: fn(h: u32, x: u32) -> u32 { return (h ^ x) *% 0x01000193 }

hash_of :: fn(k: Kind, flags: u8, elem: u32, n: i64, sig: []u32) -> u32 {
    h: u32 = 0x811c9dc5
    h = mix(h, cast(u32, k))
    h = mix(h, cast(u32, flags))
    h = mix(h, elem)
    h = mix(h, truncate(u32, cast(u64, n)))
    h = mix(h, truncate(u32, cast(u64, n) >> 32))
    for x in sig { h = mix(h, x) }
    return h
}

// The signature list of function type id as a slice of `lists`.
pub sig :: fn(t: *Table, id: u32) -> []u32 {
    f := cast(int, t.types.items[id].first)
    np := cast(int, t.lists.items[f])
    nr := cast(int, t.lists.items[f + 1 + np])
    return t.lists.items[f..f + 2 + np + nr]
}

same_struct :: fn(t: *Table, id: u32, k: Kind, flags: u8, elem: u32, n: i64, s: []u32) -> bool {
    ty := t.types.items[id]
    if ty.kind != k || ty.flags & (F_UNSAFE | F_VARIADIC) != flags || ty.elem != elem || ty.len != n { return false }
    if k != .func { return true }
    s2 := sig(t, id)
    if len(s2) != len(s) { return false }
    for i in 0..len(s) {
        if s2[i] != s[i] { return false }
    }
    return true
}

// The structural type (k, flags, elem, n, signature s), created if new.
intern :: fn(t: *Table, k: Kind, flags: u8, elem: u32, n: i64, s: []u32) -> u32 {
    h := hash_of(k, flags, elem, n, s)
    mask := len(t.tab) - 1
    i := cast(int, h) & mask
    while true {
        id := t.tab[i]
        if id == 0 { break }
        if same_struct(t, id, k, flags, elem, n, s) { return id }
        i = (i + 1) & mask
    }
    ty := Type.{ kind = k, flags = flags, elem = elem, len = n, module = -1 }
    if k == .func {
        ty.first = cast(u32, t.lists.n)
        for x in s { vec.push(&t.lists, t.a, x) }
    }
    id := cast(u32, t.types.n)
    vec.push(&t.types, t.a, ty)
    t.tab[i] = id
    t.used += 1
    if t.used * 2 > len(t.tab) { rehash(t) }
    return id
}

rehash :: fn(t: *Table) {
    n := 2 * len(t.tab)
    tab := vec.make(u32, t.a, n)
    mask := n - 1
    for k in 0..len(t.tab) {
        id := t.tab[k]
        if id == 0 { continue }
        ty := t.types.items[id]
        s := t.lists.items[0..0]
        if ty.kind == .func { s = sig(t, id) }
        h := hash_of(ty.kind, ty.flags & (F_UNSAFE | F_VARIADIC), ty.elem, ty.len, s)
        i := cast(int, h) & mask
        while tab[i] != 0 { i = (i + 1) & mask }
        tab[i] = id
    }
    vec.free_slice(t.a, t.tab)
    t.tab = tab
}

empty_sig :: fn(t: *Table) -> []u32 { return t.lists.items[0..0] }

pub ptr :: fn(t: *Table, elem: u32) -> u32 { return intern(t, .ptr, 0, elem, 0, empty_sig(t)) }
pub slice :: fn(t: *Table, elem: u32) -> u32 { return intern(t, .slice, 0, elem, 0, empty_sig(t)) }
pub opt :: fn(t: *Table, elem: u32) -> u32 { return intern(t, .opt, 0, elem, 0, empty_sig(t)) }
pub array :: fn(t: *Table, elem: u32, n: i64) -> u32 { return intern(t, .array, 0, elem, n, empty_sig(t)) }

// A function type; s = [np, p…, nr, r…] (variadic: the last parameter's
// type is the slice type []T).
pub func :: fn(t: *Table, s: []u32, is_unsafe: bool, variadic: bool) -> u32 {
    return func_d(t, s, is_unsafe, variadic, 0)
}

// The same with detail type d (err.detail.form; 0: NoDetail).
pub func_d :: fn(t: *Table, s: []u32, is_unsafe: bool, variadic: bool, d: u32) -> u32 {
    flags: u8 = 0
    if is_unsafe { flags |= F_UNSAFE }
    if variadic { flags |= F_VARIADIC }
    return intern(t, .func, flags, d, 0, s)
}

// The detail type of function type f (err.detail.form): 0 for NoDetail
// and for functions that are not error functions.
pub detail :: fn(t: *Table, f: u32) -> u32 { return t.types.items[f].elem }

pub nparams :: fn(t: *Table, f: u32) -> int {
    return cast(int, t.lists.items[t.types.items[f].first])
}

pub param :: fn(t: *Table, f: u32, i: int) -> u32 {
    return t.lists.items[cast(int, t.types.items[f].first) + 1 + i]
}

pub nresults :: fn(t: *Table, f: u32) -> int {
    first := cast(int, t.types.items[f].first)
    np := cast(int, t.lists.items[first])
    return cast(int, t.lists.items[first + 1 + np])
}

pub result :: fn(t: *Table, f: u32, i: int) -> u32 {
    first := cast(int, t.types.items[f].first)
    np := cast(int, t.lists.items[first])
    return t.lists.items[first + 2 + np + i]
}

pub is_unsafe_fn :: fn(t: *Table, f: u32) -> bool { return t.types.items[f].flags & F_UNSAFE != 0 }
pub is_variadic :: fn(t: *Table, f: u32) -> bool { return t.types.items[f].flags & F_VARIADIC != 0 }

// ---- nominal types --------------------------------------------------------

// A new nominal type of kind k (struct_t, enum_t, union_t, distinct)
// declared in module m with canonical name `name`; members come later.
pub nominal :: fn(t: *Table, k: Kind, m: int, name: string) -> u32 {
    id := cast(u32, t.types.n)
    vec.push(&t.types, t.a, Type.{ kind = k, module = m, name = name })
    return id
}

pub define_struct :: fn(t: *Table, id: u32, fields: []Field) {
    ty := &t.types.items[id]
    ty.first = cast(u32, t.fields.n)
    ty.count = cast(u32, len(fields))
    for f in fields { vec.push(&t.fields, t.a, f) }
    t.types.items[id].flags |= F_DEFINED
}

pub define_enum :: fn(t: *Table, id: u32, backing: u32, members: []Member) {
    ty := &t.types.items[id]
    ty.elem = backing
    ty.first = cast(u32, t.members.n)
    ty.count = cast(u32, len(members))
    for m in members { vec.push(&t.members, t.a, m) }
    t.types.items[id].flags |= F_DEFINED
}

pub define_union :: fn(t: *Table, id: u32, variants: []Variant) {
    ty := &t.types.items[id]
    ty.first = cast(u32, t.variants.n)
    ty.count = cast(u32, len(variants))
    for v in variants { vec.push(&t.variants, t.a, v) }
    t.types.items[id].flags |= F_DEFINED
}

pub define_distinct :: fn(t: *Table, id: u32, base: u32) {
    t.types.items[id].elem = base
    t.types.items[id].flags |= F_DEFINED
}

pub mark_bad :: fn(t: *Table, id: u32) { t.types.items[id].flags |= F_BAD | F_DEFINED }

pub field :: fn(t: *Table, id: u32, i: int) -> *Field {
    return &t.fields.items[cast(int, t.types.items[id].first) + i]
}

pub member :: fn(t: *Table, id: u32, i: int) -> *Member {
    return &t.members.items[cast(int, t.types.items[id].first) + i]
}

pub variant :: fn(t: *Table, id: u32, i: int) -> *Variant {
    return &t.variants.items[cast(int, t.types.items[id].first) + i]
}

pub count :: fn(t: *Table, id: u32) -> int { return cast(int, t.types.items[id].count) }

// The index of the field/member/variant named `name` of id, or -1.
pub find_field :: fn(t: *Table, id: u32, name: u32) -> int {
    ty := t.types.items[id]
    for i in 0..cast(int, ty.count) {
        if t.fields.items[cast(int, ty.first) + i].name == name { return i }
    }
    return -1
}

pub find_member :: fn(t: *Table, id: u32, name: u32) -> int {
    ty := t.types.items[id]
    for i in 0..cast(int, ty.count) {
        if t.members.items[cast(int, ty.first) + i].name == name { return i }
    }
    return -1
}

pub find_variant :: fn(t: *Table, id: u32, name: u32) -> int {
    ty := t.types.items[id]
    for i in 0..cast(int, ty.count) {
        if t.variants.items[cast(int, ty.first) + i].name == name { return i }
    }
    return -1
}

// ---- classification -------------------------------------------------------

// Follows `distinct` to the base representation type.
pub base :: fn(t: *Table, id: u32) -> u32 {
    b := id
    while t.types.items[b].kind == .distinct_t {
        e := t.types.items[b].elem
        if e == 0 { return T_ERR }
        b = e
    }
    return b
}

pub is_absorbing :: fn(t: *Table, id: u32) -> bool {
    k := t.types.items[id].kind
    return k == .err || k == .unknown
}

pub is_integer_kind :: fn(k: Kind) -> bool {
    switch k {
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64: return true
    else: return false
    }
}

pub is_signed_kind :: fn(k: Kind) -> bool {
    return k == .i8 || k == .i16 || k == .i32 || k == .i64
}

// Integer type (or a distinct of one)?
pub is_integer :: fn(t: *Table, id: u32) -> bool { return is_integer_kind(kind(t, base(t, id))) }
pub is_signed :: fn(t: *Table, id: u32) -> bool { return is_signed_kind(kind(t, base(t, id))) }
pub is_float :: fn(t: *Table, id: u32) -> bool {
    k := kind(t, base(t, id))
    return k == .f32 || k == .f64
}

// Bit width of an integer, float or rune kind.
pub bits :: fn(k: Kind) -> int {
    switch k {
    case .i8, .u8, .boolean: return 8
    case .i16, .u16: return 16
    case .i32, .u32, .f32, .rune, .error_val: return 32
    else: return 64
    }
}

// ---- layout ---------------------------------------------------------------

// ok_; cycle: the type contains itself by value (E0419); incomplete: a
// nominal type whose members are not known yet (E0309 if needed for a
// size); too_big: E0420; bad: an erroneous type (nothing to report).
pub Status :: enum u8 { ok_; cycle; incomplete; too_big; bad }

align_up :: fn(x: i64, a: i64) -> i64 { return (x + a - 1) / a * a }

// Computes (and caches) the layout of id (see Status).  The type found to
// fail is `*culprit`.  An incomplete result is not cached.
pub layout :: fn(t: *Table, id: u32, culprit: *u32) -> Status {
    ty := t.types.items[id]
    if ty.flags & F_LAYOUT != 0 {
        if ty.flags & F_BAD != 0 { return .bad }
        return .ok_
    }
    if ty.flags & F_BUSY != 0 {
        culprit.* = id
        return .cycle
    }
    switch ty.kind {
    case .err, .unknown:
        return .bad
    case .ptr:
        set_layout(t, id, REF_SIZE, 8, false)
        return .ok_
    case .slice:
        set_layout(t, id, SLICE_SIZE, 8, true)
        return .ok_
    case .func:
        set_layout(t, id, FN_SIZE, 8, false)
        return .ok_
    else:
    }
    if ty.kind == .struct_t || ty.kind == .enum_t || ty.kind == .union_t || ty.kind == .distinct_t {
        if ty.flags & F_DEFINED == 0 {
            culprit.* = id
            return .incomplete
        }
        if ty.flags & F_BAD != 0 { return .bad }
    }
    t.types.items[id].flags |= F_BUSY
    st := compute(t, id, culprit)
    t.types.items[id].flags &= ~F_BUSY
    if st != .ok_ && st != .incomplete { t.types.items[id].flags |= F_BAD | F_LAYOUT }
    return st
}

set_layout :: fn(t: *Table, id: u32, size: i64, al: i64, zero: bool) {
    p := &t.types.items[id]
    p.size = size
    p.align = al
    p.flags |= F_LAYOUT
    if zero { p.flags |= F_ZEROABLE }
}

compute :: fn(t: *Table, id: u32, culprit: *u32) -> Status {
    ty := t.types.items[id]
    switch ty.kind {
    case .array:
        st := layout(t, ty.elem, culprit)
        if st != .ok_ { return st }
        e := t.types.items[ty.elem]
        if e.size > 0 && ty.len > (MAX_SIZE - 1) / e.size {
            culprit.* = id
            return .too_big
        }
        set_layout(t, id, e.size * ty.len, e.align, e.flags & F_ZEROABLE != 0 || ty.len == 0)
        return .ok_
    case .opt:
        st := layout(t, ty.elem, culprit)
        if st != .ok_ { return st }
        e := t.types.items[ty.elem]
        if niche(t, id) != 0 {
            set_layout(t, id, e.size, e.align, true)
        } else {
            set_layout(t, id, align_up(e.size + 1, e.align), e.align, true)
        }
        return .ok_
    case .distinct_t:
        st := layout(t, ty.elem, culprit)
        if st != .ok_ { return st }
        e := t.types.items[ty.elem]
        set_layout(t, id, e.size, e.align, e.flags & F_ZEROABLE != 0)
        return .ok_
    case .enum_t:
        st := layout(t, ty.elem, culprit)
        if st != .ok_ { return st }
        e := t.types.items[ty.elem]
        zero := false
        for i in 0..cast(int, ty.count) {
            if t.members.items[cast(int, ty.first) + i].value == 0 { zero = true }
        }
        set_layout(t, id, e.size, e.align, zero)
        return .ok_
    case .struct_t:
        off: i64 = 0
        al: i64 = 1
        zero := true
        for i in 0..cast(int, ty.count) {
            fi := cast(int, ty.first) + i
            ft := t.fields.items[fi].ty
            st := layout(t, ft, culprit)
            if st != .ok_ { return st }
            e := t.types.items[ft]
            off = align_up(off, e.align)
            t.fields.items[fi].off = off
            if e.size >= MAX_SIZE - off {
                culprit.* = id
                return .too_big
            }
            off += e.size
            if e.align > al { al = e.align }
            if e.flags & F_ZEROABLE == 0 { zero = false }
        }
        set_layout(t, id, align_up(off, al), al, zero)
        return .ok_
    case .union_t:
        tag: i64 = 1
        if ty.count > 256 { tag = 2 }
        pal: i64 = 1
        psize: i64 = 0
        zero := true
        for i in 0..cast(int, ty.count) {
            vt := t.variants.items[cast(int, ty.first) + i].ty
            if vt == 0 { continue }
            st := layout(t, vt, culprit)
            if st != .ok_ { return st }
            e := t.types.items[vt]
            if e.align > pal { pal = e.align }
            if e.size > psize { psize = e.size }
            if i == 0 && e.flags & F_ZEROABLE == 0 { zero = false }
        }
        poff := align_up(tag, pal)
        if psize >= MAX_SIZE - poff {
            culprit.* = id
            return .too_big
        }
        al := pal
        if tag > al { al = tag }
        set_layout(t, id, align_up(poff + psize, al), al, zero)
        t.types.items[id].tag = cast(u32, tag)
        return .ok_
    else:
        return .bad
    }
}

// The layout of optional type opt (type.opt.niche): 1 a niche on the
// address (?*T, ?any, ?fn), 2 a niche on the length (?[]T, ?string: none
// has an all-ones length), 0 a flag after the payload.
pub niche :: fn(t: *Table, opt: u32) -> int {
    switch kind(t, base(t, get(t, base(t, opt)).elem)) {
    case .ptr, .any, .func: return 1
    case .slice, .string: return 2
    else: return 0
    }
}

// Size, alignment and zeroability; the layout must be computable (callers
// check `layout` first; an erroneous type reports 0 / 1 / true).
pub tsize :: fn(t: *Table, id: u32) -> i64 {
    c: u32 = 0
    if layout(t, id, &c) != .ok_ { return 0 }
    return t.types.items[id].size
}

pub talign :: fn(t: *Table, id: u32) -> i64 {
    c: u32 = 0
    if layout(t, id, &c) != .ok_ { return 1 }
    return t.types.items[id].align
}

pub zeroable :: fn(t: *Table, id: u32) -> bool {
    c: u32 = 0
    if layout(t, id, &c) != .ok_ { return true }
    return t.types.items[id].flags & F_ZEROABLE != 0
}

// Zeroability without computing a layout: a type containing a non-optional
// pointer, any or function value outside slices and optionals is not
// zeroable (type.zero.def).  Safe on incomplete types (treated as zeroable).
pub zeroable_shallow :: fn(t: *Table, id: u32) -> bool {
    ty := t.types.items[id]
    switch ty.kind {
    case .ptr, .any, .func, .type_val: return false
    case .array: return ty.len == 0 || zeroable_shallow(t, ty.elem)
    case .distinct_t:
        if ty.elem == 0 { return true }
        return zeroable_shallow(t, ty.elem)
    case .struct_t, .enum_t, .union_t: return zeroable(t, id)
    else: return true
    }
}

// Is id C-compatible (ffi.ctype.def)?
pub c_compatible :: fn(t: *Table, id: u32) -> bool {
    ty := t.types.items[id]
    switch ty.kind {
    case .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .f32, .f64, .rawptr, .enum_t:
        return true
    case .err, .unknown:
        return true
    case .array: return c_compatible(t, ty.elem)
    case .distinct_t: return ty.elem != 0 && c_compatible(t, ty.elem)
    case .func:
        if ty.flags & F_UNSAFE == 0 { return false }
        s := sig(t, id)
        for i in 0..len(s) {
            np := cast(int, s[0])
            if i == 0 || i == np + 1 { continue }
            if !c_compatible(t, s[i]) { return false }
        }
        return true
    case .struct_t:
        for i in 0..cast(int, ty.count) {
            if !c_compatible(t, t.fields.items[cast(int, ty.first) + i].ty) { return false }
        }
        return true
    else:
        return false
    }
}

// ---- canonical names (type.name.canonical) --------------------------------

pub write_name :: fn(t: *Table, id: u32, b: *str.Builder) {
    ty := t.types.items[id]
    switch ty.kind {
    case .ptr:
        w(b, "*")
        write_name(t, ty.elem, b)
    case .slice:
        w(b, "[]")
        write_name(t, ty.elem, b)
    case .opt:
        w(b, "?")
        write_name(t, ty.elem, b)
    case .array:
        w(b, "[")
        if str.append_int(b, ty.len) != ok { panic("out of memory") }
        w(b, "]")
        write_name(t, ty.elem, b)
    case .func:
        if ty.flags & F_UNSAFE != 0 { w(b, "unsafe ") }
        w(b, "fn(")
        np := nparams(t, id)
        for i in 0..np {
            if i > 0 { w(b, ", ") }
            pt := param(t, id, i)
            if i == np - 1 && ty.flags & F_VARIADIC != 0 {
                w(b, "..")
                pt = t.types.items[pt].elem
            }
            write_name(t, pt, b)
        }
        w(b, ")")
        nr := nresults(t, id)
        if nr == 1 {
            w(b, " -> ")
            write_result(t, id, 0, b)
        } else if nr > 1 {
            w(b, " -> (")
            for i in 0..nr {
                if i > 0 { w(b, ", ") }
                write_result(t, id, i, b)
            }
            w(b, ")")
        }
    else:
        w(b, ty.name)
    }
}

// Result i of function type id; the last one as Error(D) when the
// function has a detail type (type.name.canonical).
write_result :: fn(t: *Table, id: u32, i: int, b: *str.Builder) {
    d := t.types.items[id].elem
    if d != 0 && i == nresults(t, id) - 1 {
        w(b, "Error(")
        write_name(t, d, b)
        w(b, ")")
        return
    }
    write_name(t, result(t, id, i), b)
}

w :: fn(b: *str.Builder, s: string) {
    if str.append(b, s) != ok { panic("out of memory") }
}

// The canonical name of id, allocated from a.
pub name :: fn(t: *Table, id: u32, a: *Allocator) -> string {
    b := str.builder(a)
    write_name(t, id, &b)
    return str.finish(&b)
}

test "structural types are hash-consed" (sys: *System) {
    t := init(sys.alloc)
    defer release(&t)
    p1 := ptr(&t, T_I64)
    p2 := ptr(&t, T_INT)
    p3 := ptr(&t, T_U64)
    assert(p1 == p2 && p1 != p3)
    s := slice(&t, p1)
    s2 := slice(&t, ptr(&t, T_I64))
    assert(s2 == s)
    a1 := array(&t, T_U8, 3)
    a2 := array(&t, T_U8, 3)
    a3 := array(&t, T_U8, 4)
    assert(a1 == a2 && a1 != a3)
    sg := [5]u32.{ 2, T_I64, T_STRING, 1, T_BOOL }
    f1 := func(&t, sg[..], false, false)
    f2 := func(&t, sg[..], false, false)
    f3 := func(&t, sg[..], true, false)
    assert(f1 == f2 && f1 != f3)
    np := nparams(&t, f1)
    p := param(&t, f1, 1)
    nr := nresults(&t, f1)
    r := result(&t, f1, 0)
    assert(np == 2 && p == T_STRING && nr == 1 && r == T_BOOL)
    for i in 0..2000 { _ = array(&t, T_U8, cast(i64, i)) }
    a4 := array(&t, T_U8, 3)
    p4 := ptr(&t, T_I64)
    assert(a4 == a1 && p4 == p1)
    n := name(&t, f1, sys.alloc)
    assert(n == "fn(i64, string) -> bool")
    str.free(sys.alloc, n)
}

test "layouts" (sys: *System) {
    t := init(sys.alloc)
    defer release(&t)
    c: u32 = 0
    z1 := tsize(&t, ptr(&t, T_U8))
    z2 := tsize(&t, slice(&t, T_U8))
    z3 := tsize(&t, T_ANY)
    assert(z1 == 16 && z2 == 24 && z3 == 24)
    z4 := tsize(&t, opt(&t, ptr(&t, T_U8)))
    z5 := tsize(&t, opt(&t, T_U32))
    z6 := tsize(&t, opt(&t, T_U8))
    assert(z4 == 16 && z5 == 8 && z6 == 2)
    s := nominal(&t, .struct_t, 0, "main.S")
    fs := [3]Field.{ Field.{ name = 1, ty = T_U8 }, Field.{ name = 2, ty = T_I64 }, Field.{ name = 3, ty = T_U16 } }
    define_struct(&t, s, fs[..])
    st := layout(&t, s, &c)
    assert(st == .ok_ && t.types.items[s].size == 24 && t.types.items[s].align == 8)
    assert(t.fields.items[t.types.items[s].first + 1].off == 8 && t.fields.items[t.types.items[s].first + 2].off == 16)
    assert(t.types.items[s].flags & F_ZEROABLE != 0)
    r := nominal(&t, .struct_t, 0, "main.R")
    rf := [1]Field.{ Field.{ name = 1, ty = opt(&t, r) } }
    define_struct(&t, r, rf[..])
    st = layout(&t, r, &c)
    assert(st == .cycle && c == r)
    u := nominal(&t, .union_t, 0, "main.U")
    vs := [3]Variant.{ Variant.{ name = 1, ty = T_I64 }, Variant.{ name = 2, ty = ptr(&t, u) }, Variant.{ name = 3 } }
    define_union(&t, u, vs[..])
    st = layout(&t, u, &c)
    assert(st == .ok_ && t.types.items[u].size == 24 && t.types.items[u].align == 8)
    big := array(&t, array(&t, T_U64, 0x4000_0000), 0x4000_0000)
    st = layout(&t, big, &c)
    assert(st == .too_big)
}
