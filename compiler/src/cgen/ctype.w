// cgen/ctype.w: C types of W types (design.md §13.1 "Types").
//
// Integers, bool, rune, Error, type and enums are the w_ exact-width types,
// floats float/double, rawptr w_rawptr, function values w_fnptr,
// references w_ref, slices and strings w_slice, any w_any, niche optionals
// the type of their payload, std/raw.Block and std/core.File the runtime's
// w_Block and w_File.  Structs, arrays and flag optionals become C structs
// when every member has an exact C layout of non-zero size; everything else
// (unions, zero-size members) is a byte union with an alignment member,
// accessed with memcpy, and zero-size types are w_zst (never copied: every
// copy uses the W size).  Every emitted type gets a compile-time check of
// its size and field offsets (ctarget.layout).

REP_NONE   : u8 : 0
REP_INT    : u8 : 1       // integers, bool, rune, Error, type, enums
REP_F32    : u8 : 2
REP_F64    : u8 : 3
REP_RAWPTR : u8 : 4
REP_FN     : u8 : 5
REP_REF    : u8 : 6
REP_SLICE  : u8 : 7
REP_ANY    : u8 : 8
REP_STRUCT : u8 : 9       // a C struct with the W fields
REP_ARRAY  : u8 : 10      // struct { E a[N]; }
REP_FOPT   : u8 : 11      // struct { P v; w_bool s; }
REP_BYTES  : u8 : 12      // union { unsigned char b[S]; A w_a; }
REP_ZST    : u8 : 13      // size 0
REP_BLOCK  : u8 : 14      // w_Block
REP_FILE   : u8 : 15      // w_File

grow_types :: fn(g: *Gen) {
    while g.ctn.n < g.tt.types.n {
        vec.push(&g.ctn, g.a, "")
        vec.push(&g.crep, g.a, REP_NONE)
    }
}

rep :: fn(g: *Gen, t: u32) -> u8 {
    _ = ctype(g, t)
    return g.crep.items[cast(int, t)]
}

// Is t's C type exact (the C layout is the W layout, size > 0)?
exact :: fn(g: *Gen, t: u32) -> bool {
    r := rep(g, t)
    return r != REP_BYTES && r != REP_ZST
}

// The C type of W type t.
ctype :: fn(g: *Gen, t: u32) -> string {
    grow_types(g)
    if g.ctn.items[cast(int, t)] != "" { return g.ctn.items[cast(int, t)] }
    tt := g.tt
    bt := types.base(tt, t)
    nm := ""
    r := REP_INT
    switch types.kind(tt, bt) {
    case .boolean: nm = "w_bool"
    case .i8: nm = "w_i8"
    case .i16: nm = "w_i16"
    case .i32: nm = "w_i32"
    case .i64: nm = "w_i64"
    case .u8: nm = "w_u8"
    case .u16: nm = "w_u16"
    case .u32, .rune, .error_val, .type_val: nm = "w_u32"
    case .u64: nm = "w_u64"
    case .f32:
        nm = "float"
        r = REP_F32
    case .f64:
        nm = "double"
        r = REP_F64
    case .rawptr:
        nm = "w_rawptr"
        r = REP_RAWPTR
    case .func:
        nm = "w_fnptr"
        r = REP_FN
    case .enum_t:
        nm = ctype(g, types.get(tt, bt).elem)
    case .ptr:
        nm = "w_ref"
        r = REP_REF
    case .slice, .string:
        nm = "w_slice"
        r = REP_SLICE
    case .any:
        nm = "w_any"
        r = REP_ANY
    case .opt:
        e := types.get(tt, bt).elem
        if ir.opt_niche(tt, bt) != 0 {
            nm = ctype(g, e)
            r = rep(g, e)
        } else {
            return compound(g, t, bt)
        }
    case .struct_t, .array, .union_t:
        return compound(g, t, bt)
    else:
        nm = "w_zst"
        r = REP_ZST
    }
    set_ctype(g, t, nm, r)
    return g.ctn.items[cast(int, t)]
}

set_ctype :: fn(g: *Gen, t: u32, nm: string, r: u8) {
    c, err := str.clone(g.a, nm)
    if err != ok { panic("out of memory") }
    g.ctn.items[cast(int, t)] = c
    g.crep.items[cast(int, t)] = r
}

// Structs, arrays, flag optionals and unions (bt = base of t).
compound :: fn(g: *Gen, t: u32, bt: u32) -> string {
    tt := g.tt
    if bt != t {
        // distinct: the base's C type
        nm := ctype(g, bt)
        set_ctype(g, t, nm, g.crep.items[cast(int, bt)])
        return g.ctn.items[cast(int, t)]
    }
    size := ir.size(tt, t)
    if size == 0 {
        set_ctype(g, t, "w_zst", REP_ZST)
        return g.ctn.items[cast(int, t)]
    }
    ty := types.get(tt, t).*
    if ty.kind == .struct_t && ty.name == "std/raw.Block" {
        set_ctype(g, t, "w_Block", REP_BLOCK)
        return g.ctn.items[cast(int, t)]
    }
    if ty.kind == .struct_t && ty.name == "std/core.File" {
        set_ctype(g, t, "w_File", REP_FILE)
        return g.ctn.items[cast(int, t)]
    }
    // can it be a C struct?
    r := REP_BYTES
    switch ty.kind {
    case .struct_t:
        r = REP_STRUCT
        for i in 0..types.count(tt, t) {
            ft := types.field(tt, t, i).ty
            if !exact(g, ft) { r = REP_BYTES }
        }
    case .array:
        if exact(g, ty.elem) { r = REP_ARRAY }
    case .opt:
        if exact(g, ty.elem) { r = REP_FOPT }
    else:
    }
    // the name
    b: Buf
    defer vec.free(&b, g.a)
    bs(&b, g.a, "t")
    bu(&b, g.a, cast(u64, t))
    vec.push(&b, g.a, '_')
    tn := types.name(tt, t, g.a)
    sanitize(&b, g.a, tn, 40)
    str.free(g.a, tn)
    nm := to_string(g.a, vec.view(&b))
    g.ctn.items[cast(int, t)] = nm
    g.crep.items[cast(int, t)] = r
    // the definition
    o := g.out
    g.out = &g.tdefs
    switch r {
    case REP_STRUCT:
        s(g, "typedef struct {")
        for i in 0..types.count(tt, t) {
            s(g, " ")
            s(g, ctype(g, types.field(tt, t, i).ty))
            s(g, " ")
            member(g, t, i)
            s(g, ";")
        }
        s(g, " } ")
        s(g, nm)
        s(g, ";\n")
    case REP_ARRAY:
        s(g, "typedef struct { ")
        s(g, ctype(g, ty.elem))
        s(g, " a[")
        si(g, ty.len)
        s(g, "]; } ")
        s(g, nm)
        s(g, ";\n")
    case REP_FOPT:
        s(g, "typedef struct { ")
        s(g, ctype(g, ty.elem))
        s(g, " v; w_bool s; } ")
        s(g, nm)
        s(g, ";\n")
    else:
        s(g, "typedef union { unsigned char b[")
        si(g, size)
        s(g, "]; ")
        al := ir.align(tt, t)
        if al >= 8 { s(g, "w_u64") } else if al >= 4 { s(g, "w_u32") } else if al >= 2 { s(g, "w_u16") } else { s(g, "unsigned char") }
        s(g, " w_a; } ")
        s(g, nm)
        s(g, ";\n")
    }
    // layout check
    s(g, "typedef char w_check_")
    s(g, nm)
    s(g, "[sizeof(")
    s(g, nm)
    s(g, ") == ")
    si(g, size)
    s(g, "UL")
    if r == REP_STRUCT {
        for i in 0..types.count(tt, t) {
            s(g, " && offsetof(")
            s(g, nm)
            s(g, ", ")
            member(g, t, i)
            s(g, ") == ")
            si(g, types.field(tt, t, i).off)
            s(g, "UL")
        }
    } else if r == REP_FOPT {
        s(g, " && offsetof(")
        s(g, nm)
        s(g, ", s) == ")
        si(g, ir.size(tt, ty.elem))
        s(g, "UL")
    }
    s(g, " ? 1 : -1];\n")
    g.out = o
    return nm
}

C_RESERVED :: [56]string.{
    "auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else",
    "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register",
    "restrict", "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union",
    "unsigned", "void", "volatile", "while", "asm", "typeof", "bool", "true", "false", "errno",
    "stdin", "stdout", "stderr", "assert", "offsetof", "setjmp", "major", "minor", "makedev", "st_atime",
    "st_mtime", "st_ctime", "unix", "linux", "alloca", "i386",
}

// Writes the C member name of field i of struct type t: the W name (a C
// keyword, a macro of the included headers or an all-capital name gets a
// trailing '_'), or f<index> when two fields would collide.
member :: fn(g: *Gen, t: u32, i: int) {
    tt := g.tt
    if member_clash(g, t) {
        s(g, "f")
        u(g, cast(u64, i))
        return
    }
    nm := intern.name(g.c.names, types.field(tt, t, i).name)
    s(g, nm)
    if needs_suffix(nm) { s(g, "_") }
}

needs_suffix :: fn(nm: string) -> bool {
    for k in C_RESERVED {
        if k == nm { return true }
    }
    lower := false
    letter := false
    for c in sbytes(nm) {
        if c >= 'a' && c <= 'z' { lower = true }
        if c >= 'A' && c <= 'Z' { letter = true }
    }
    if letter && !lower { return true }
    // reserved spellings (leading underscore + capital or two underscores)
    return len(nm) >= 2 && nm[0] == '_' && (nm[1] == '_' || nm[1] >= 'A' && nm[1] <= 'Z')
}

// Would two fields of struct t get the same C member name?
member_clash :: fn(g: *Gen, t: u32) -> bool {
    tt := g.tt
    n := types.count(tt, t)
    for i in 0..n {
        a := intern.name(g.c.names, types.field(tt, t, i).name)
        if !needs_suffix(a) { continue }
        // a_ might be another field's name
        for j in 0..n {
            b := intern.name(g.c.names, types.field(tt, t, j).name)
            if len(b) == len(a) + 1 && b[..len(a)] == a && b[len(a)] == '_' { return true }
        }
    }
    return false
}

// The C function pointer type of W function type ft.
fnptr_type :: fn(g: *Gen, ft: u32) -> string {
    while g.fpt.n < g.tt.types.n { vec.push(&g.fpt, g.a, "") }
    if g.fpt.items[cast(int, ft)] != "" { return g.fpt.items[cast(int, ft)] }
    tt := g.tt
    b: Buf
    defer vec.free(&b, g.a)
    o := g.out
    g.out = &b
    nr := types.nresults(tt, ft)
    if nr == 0 { s(g, "void") } else { s(g, ctype(g, types.result(tt, ft, 0))) }
    s(g, " (*)(")
    np := types.nparams(tt, ft)
    for i in 0..np {
        if i > 0 { s(g, ", ") }
        s(g, ctype(g, types.param(tt, ft, i)))
    }
    for i in 1..nr {
        if np + i > 1 { s(g, ", ") }
        s(g, ctype(g, types.result(tt, ft, i)))
        s(g, " *")
    }
    d := slot_type(g, ft)
    if d != 0 {
        if np + nr > 1 || np > 0 { s(g, ", ") }
        s(g, ctype(g, d))
        s(g, " *")
    }
    if np + nr <= 1 && np == 0 && d == 0 { s(g, "void") }
    s(g, ")")
    g.out = o
    r := to_string(g.a, vec.view(&b))
    g.fpt.items[cast(int, ft)] = r
    return r
}

// ---- member paths ---------------------------------------------------------------------------

PATH_FAIL : int : 0
PATH_SAME : int : 1     // the member has the wanted C type
PATH_ADDR : int : 2     // a w_rawptr member read or written as a 64-bit integer
PATH_SIGN : int : 3     // a w_u64/w_i64 member read or written as the other

// Appends to g.path the member path of the bytes [off, off + size(want))
// of a value of type t; returns how the member relates to want.
resolve :: fn(g: *Gen, t: u32, off: i64, want: u32) -> int {
    ct := ctype(g, t)
    wt := ctype(g, want)
    wsz := ir.size(g.tt, want)
    if off == 0 && ct == wt && ir.size(g.tt, t) == wsz { return PATH_SAME }
    tt := g.tt
    bt := types.base(tt, t)
    switch rep(g, t) {
    case REP_STRUCT:
        if types.kind(tt, bt) != .struct_t { return PATH_FAIL }
        for i in 0..types.count(tt, bt) {
            fd := types.field(tt, bt, i).*
            fs := ir.size(tt, fd.ty)
            if off >= fd.off && off + wsz <= fd.off + fs {
                vec.push(&g.path, g.a, '.')
                o := g.out
                g.out = &g.path
                member(g, bt, i)
                g.out = o
                return resolve(g, fd.ty, off - fd.off, want)
            }
        }
        return PATH_FAIL
    case REP_ARRAY:
        ty := types.get(tt, bt).*
        es := ir.size(tt, ty.elem)
        k := off / es
        if (off - k * es) + wsz > es { return PATH_FAIL }
        bs(&g.path, g.a, ".a[")
        bi(&g.path, g.a, k)
        vec.push(&g.path, g.a, ']')
        return resolve(g, ty.elem, off - k * es, want)
    case REP_FOPT:
        e := types.get(tt, bt).elem
        es := ir.size(tt, e)
        if off + wsz <= es {
            bs(&g.path, g.a, ".v")
            return resolve(g, e, off, want)
        }
        if off == es && wt == "w_bool" {
            bs(&g.path, g.a, ".s")
            return PATH_SAME
        }
        return PATH_FAIL
    case REP_REF, REP_SLICE, REP_ANY, REP_BLOCK, REP_FILE:
        r := rep(g, t)
        mt := ""
        if r == REP_FILE {
            if off != 0 { return PATH_FAIL }
            bs(&g.path, g.a, ".handle")
            mt = "w_u64"
        } else if off == 0 {
            bs(&g.path, g.a, ".addr")
            mt = "w_rawptr"
        } else if off == 8 && r == REP_BLOCK {
            bs(&g.path, g.a, ".header")
            mt = "w_rawptr"
        } else if off == 16 && r == REP_BLOCK {
            bs(&g.path, g.a, ".size")
            mt = "w_i64"
        } else if off == 8 {
            bs(&g.path, g.a, ".gen")
            mt = "w_u32"
        } else if off == 12 {
            bs(&g.path, g.a, ".hoff")
            mt = "w_u32"
        } else if off == 16 && r == REP_SLICE {
            bs(&g.path, g.a, ".len")
            mt = "w_u64"
        } else if off == 16 && r == REP_ANY {
            bs(&g.path, g.a, ".tid")
            mt = "w_u32"
        } else if off == 20 && r == REP_ANY {
            bs(&g.path, g.a, ".pad")
            mt = "w_u32"
        } else {
            return PATH_FAIL
        }
        msz: i64 = 8
        if mt == "w_u32" { msz = 4 }
        if wsz != msz { return PATH_FAIL }
        if mt == wt { return PATH_SAME }
        if mt == "w_rawptr" && (wt == "w_u64" || wt == "w_i64") { return PATH_ADDR }
        if (mt == "w_u64" || mt == "w_i64") && (wt == "w_u64" || wt == "w_i64") { return PATH_SIGN }
        return PATH_FAIL
    else:
        return PATH_FAIL
    }
}
