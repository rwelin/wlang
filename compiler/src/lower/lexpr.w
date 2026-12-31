// lower/lexpr.w: expressions, places, calls and builtins (ir.md §5).

// ---- constants -------------------------------------------------------------------------------

known :: fn(v: u32) -> bool { return v > check.V_DEFER }

elem :: fn(l: *Lowerer, t: u32) -> u32 { return types.get(l.tt, types.base(l.tt, t)).elem }

bkind :: fn(l: *Lowerer, t: u32) -> types.Kind { return types.kind(l.tt, types.base(l.tt, t)) }

tsize :: fn(l: *Lowerer, t: u32) -> i64 { return ir.size(l.tt, t) }

ptr_to :: fn(l: *Lowerer, t: u32) -> u32 { return types.ptr(l.tt, t) }

is_agg :: fn(l: *Lowerer, t: u32) -> bool { return ir.class(l.tt, t) == .agg }

dummy :: fn(l: *Lowerer) -> u32 { return kint(l, T_INT, 0) }

// The bits of int or float constant x as a register of type t (an f32
// is its 32-bit pattern; consts and blobs use the target representation).
scalar_bits :: fn(l: *Lowerer, x: check.Val, t: u32) -> u64 {
    k := bkind(l, t)
    if k == .f32 {
        f := bitcast(f64, x.bits)
        if x.kind == .int_ { f = cast(f64, bitcast(i64, x.bits)) }
        return cast(u64, bitcast(u32, cast(f32, f)))
    }
    if k == .f64 && x.kind == .int_ { return bitcast(u64, cast(f64, bitcast(i64, x.bits))) }
    return x.bits
}

// The register holding comptime value v as a value of type t.
val_reg :: fn(l: *Lowerer, v: u32, t: u32) -> u32 {
    x := l.c.vals.items[v]
    switch x.kind {
    case .int_, .float_:
        if is_agg(l, t) { return blob_val(l, v, t) }
        return kint(l, t, scalar_bits(l, x, t))
    case .err_:
        return kint(l, t, err_of(l, x.bits))
    case .str_:
        if bkind(l, t) != .string { return blob_val(l, v, t) }
        st := T_STRING
        if types.base(l.tt, t) == types.T_BYTES { st = types.T_BYTES }
        return kstr(l, l.c.vbytes.items[cast(int, x.a)..cast(int, x.a + x.b)], st)
    case .fn_:
        return kfunc(l, t, func_of(l, cast(int, x.bits)))
    case .opt_none:
        return kzero(l, t)
    case .opt_some, .agg, .union_:
        return blob_val(l, v, t)
    case .type_:
        // only at compile time: a type is its index (ir.md §8)
        if !l.ct { panic("lower: internal error (val_reg)") }
        return kint(l, types.T_TYPE, x.bits)
    else:
        panic("lower: internal error (val_reg)")
    }
}

blob_val :: fn(l: *Lowerer, v: u32, t: u32) -> u32 {
    for i in 0..l.cache.n {
        e := l.cache.items[i]
        if e.k == K_BLOB && e.ty == t && e.x == cast(u64, v) { return e.reg }
    }
    m := l.m
    sz := cast(int, tsize(l, t))
    off := m.bbytes.n
    for i in 0..sz { vec.push(&m.bbytes, m.a, 0) }
    r0 := m.relocs.n
    write_val(l, off, v, t)
    for k in r0..m.relocs.n { m.relocs.items[k].at -= off }    // relative to the blob
    b := cast(u32, m.blobs.n)
    vec.push(&m.blobs, m.a, ir.Blob.{ ty = t, off = off, size = sz, reloc0 = r0, nrelocs = m.relocs.n - r0 })
    d := new_reg(l, t)
    l.rflag.items[cast(int, d) - 1] = 2
    vec.push(&l.cache, l.a, Cached.{ k = K_BLOB, ty = t, x = cast(u64, v), y = cast(u64, b), reg = d })
    emit_in(l, 0, Ins.{ op = .blob, ty = t, dst = d, a = b })
    return d
}

put :: fn(l: *Lowerer, at: int, bits: u64, n: int) {
    for i in 0..n { l.m.bbytes.items[at + i] = truncate(u8, bits >> cast(u64, 8 * i)) }
}

reloc :: fn(l: *Lowerer, at: int, kind: u8, target: u32, n: int) {
    vec.push(&l.m.relocs, l.m.a, ir.Reloc.{ at = at, kind = kind, target = target, len = n })
}

// Writes value v of type t at blob byte offset at (relative to bbytes).
write_val :: fn(l: *Lowerer, at: int, v: u32, t: u32) {
    if v == 0 {
        write_zero(l, at, t)
        return
    }
    x := l.c.vals.items[v]
    bt := types.base(l.tt, t)
    k := types.kind(l.tt, bt)
    switch x.kind {
    case .int_:
        put(l, at, x.bits, ir.int_bits(l.tt, t) / 8)
    case .float_:
        if k == .f32 {
            put(l, at, cast(u64, bitcast(u32, cast(f32, bitcast(f64, x.bits)))), 4)
        } else {
            put(l, at, x.bits, 8)
        }
    case .err_:
        put(l, at, err_of(l, x.bits), 4)
    case .str_:
        b := l.c.vbytes.items[cast(int, x.a)..cast(int, x.a + x.b)]
        reloc(l, at - 0, ir.RELOC_STR, ir.data_str(l.m, b), len(b))
    case .fn_:
        reloc(l, at, ir.RELOC_FN, func_of(l, cast(int, x.bits)), 0)
    case .type_:
        if !l.ct { panic("lower: internal error (write_val)") }
        put(l, at, x.bits, 4)
    case .opt_none:
        write_zero(l, at, t)
    case .opt_some:
        et := types.get(l.tt, bt).elem
        write_val(l, at, x.a, et)
        if ir.opt_niche(l.tt, bt) == 0 { put(l, at + cast(int, tsize(l, et)), 1, 1) }
    case .agg:
        if k == .struct_t {
            for i in 0..types.count(l.tt, bt) {
                fd := types.field(l.tt, bt, i).*
                ev: u32 = 0
                if x.b != 0 { ev = l.c.velems.items[cast(int, x.a) + i] }
                write_val(l, at + cast(int, fd.off), ev, fd.ty)
            }
        } else if k == .array {
            et := types.get(l.tt, bt).elem
            es := cast(int, tsize(l, et))
            n := cast(int, types.get(l.tt, bt).len)
            for i in 0..n {
                ev: u32 = 0
                if x.b != 0 { ev = l.c.velems.items[cast(int, x.a) + i] }
                write_val(l, at + i * es, ev, et)
            }
        } else {
            write_zero(l, at, t)
        }
    case .union_:
        put(l, at, x.bits, ir.union_tag_size(l.tt, bt))
        vt := types.variant(l.tt, bt, cast(int, x.bits)).ty
        if vt != 0 && x.a != 0 { write_val(l, at + cast(int, ir.union_payload_off(l.tt, bt)), x.a, vt) }
    else:
        panic("lower: internal error (write_val)")
    }
}

// The zero value of t at blob offset at (all zero bytes except the none
// length of ?[]T / ?string, type.zero.bits).
write_zero :: fn(l: *Lowerer, at: int, t: u32) {
    bt := types.base(l.tt, t)
    switch types.kind(l.tt, bt) {
    case .opt:
        if ir.opt_niche(l.tt, bt) == 2 { put(l, at + 16, 0xFFFF_FFFF_FFFF_FFFF, 8) }
    case .struct_t:
        for i in 0..types.count(l.tt, bt) {
            fd := types.field(l.tt, bt, i).*
            write_zero(l, at + cast(int, fd.off), fd.ty)
        }
    case .array:
        et := types.get(l.tt, bt).elem
        if !needs_zero_fill(l, et) { return }
        es := cast(int, tsize(l, et))
        for i in 0..cast(int, types.get(l.tt, bt).len) { write_zero(l, at + i * es, et) }
    else:
    }
}

// Does the zero value of t contain non-zero bytes?
needs_zero_fill :: fn(l: *Lowerer, t: u32) -> bool {
    bt := types.base(l.tt, t)
    switch types.kind(l.tt, bt) {
    case .opt: return ir.opt_niche(l.tt, bt) == 2
    case .struct_t:
        for i in 0..types.count(l.tt, bt) {
            if needs_zero_fill(l, types.field(l.tt, bt, i).ty) { return true }
        }
        return false
    case .array: return needs_zero_fill(l, types.get(l.tt, bt).elem)
    else: return false
    }
}

// The poison value of t (type.poison.def).
poison_reg :: fn(l: *Lowerer, t: u32) -> u32 {
    if types.zeroable(l.tt, t) { return kzero(l, t) }
    m := l.m
    sz := cast(int, tsize(l, t))
    off := m.bbytes.n
    for i in 0..sz { vec.push(&m.bbytes, m.a, 0) }
    r0 := m.relocs.n
    write_poison(l, off, t)
    for k in r0..m.relocs.n { m.relocs.items[k].at -= off }
    b := cast(u32, m.blobs.n)
    vec.push(&m.blobs, m.a, ir.Blob.{ ty = t, off = off, size = sz, reloc0 = r0, nrelocs = m.relocs.n - r0 })
    d := new_reg(l, t)
    emit_in(l, 0, Ins.{ op = .blob, ty = t, dst = d, a = b })
    return d
}

write_poison :: fn(l: *Lowerer, at: int, t: u32) {
    bt := types.base(l.tt, t)
    switch types.kind(l.tt, bt) {
    case .ptr, .any: reloc(l, at, ir.RELOC_POISON_PTR, 0, 0)
    case .func: reloc(l, at, ir.RELOC_POISON_FN, 0, 0)
    case .enum_t:
        if !types.zeroable(l.tt, bt) && types.count(l.tt, bt) > 0 {
            put(l, at, types.member(l.tt, bt, 0).value, ir.int_bits(l.tt, bt) / 8)
        }
    case .struct_t:
        for i in 0..types.count(l.tt, bt) {
            fd := types.field(l.tt, bt, i).*
            write_poison(l, at + cast(int, fd.off), fd.ty)
        }
    case .array:
        et := types.get(l.tt, bt).elem
        es := cast(int, tsize(l, et))
        for i in 0..cast(int, types.get(l.tt, bt).len) { write_poison(l, at + i * es, et) }
    case .union_t:
        vt := types.variant(l.tt, bt, 0).ty
        if vt != 0 { write_poison(l, at + cast(int, ir.union_payload_off(l.tt, bt)), vt) }
    else:
        write_zero(l, at, t)
    }
}

// ---- conversions -------------------------------------------------------------------------------

// A fresh register of type t holding its zero value (for building
// aggregates with insert).
fresh_zero :: fn(l: *Lowerer, t: u32) -> u32 {
    d := new_reg(l, t)
    emit(l, Ins.{ op = .zero, ty = t, dst = d })
    return d
}

insert :: fn(l: *Lowerer, d: u32, off: i64, v: u32) {
    emit(l, Ins.{ op = .insert, ty = reg_ty(l, v), dst = d, a = v, b = cast(u32, off) })
}

extract :: fn(l: *Lowerer, r: u32, off: i64, t: u32) -> u32 {
    if off == 0 && reg_ty(l, r) == t { return r }
    d := new_reg(l, t)
    emit(l, Ins.{ op = .extract, ty = t, dst = d, a = r, b = cast(u32, off) })
    return d
}

// Reinterprets r as type t (same size).
retype :: fn(l: *Lowerer, r: u32, t: u32) -> u32 {
    if reg_ty(l, r) == t { return r }
    d := new_reg(l, t)
    emit(l, Ins.{ op = .mov, ty = t, dst = d, a = r })
    return d
}

// T -> ?T.
wrap :: fn(l: *Lowerer, r: u32, ot: u32) -> u32 {
    if ir.opt_niche(l.tt, ot) != 0 { return retype(l, r, ot) }
    d := fresh_zero(l, ot)
    et := elem(l, ot)
    insert(l, d, 0, r)
    insert(l, d, tsize(l, et), kint(l, T_BOOL, 1))
    return d
}

// The implicit conversion of r (type from) to type to (expr.assignable).
conv :: fn(l: *Lowerer, r: u32, from: u32, to: u32) -> u32 {
    if from == to { return r }
    if types.is_absorbing(l.tt, to) || to == 0 { panic("lower: internal error (conv)") }
    if bkind(l, to) == .opt && elem(l, to) == from { return wrap(l, r, to) }
    if types.base(l.tt, to) == types.base(l.tt, from) { return retype(l, r, to) }
    panic("lower: internal error (conv)")
}

// The value of n converted to type t.
expr_to :: fn(l: *Lowerer, n: u32, t: u32) -> u32 {
    v := l.a_val[n]
    if known(v) && t != 0 && !types.is_absorbing(l.tt, t) && (l.ct || l.c.vals.items[v].kind != .type_) {
        x := l.c.vals.items[v]
        if bkind(l, t) == .opt {
            if x.kind == .opt_none { return kzero(l, t) }
            if x.kind == .opt_some { return val_reg(l, v, t) }
            return wrap(l, val_reg(l, v, elem(l, t)), t)
        }
        return val_reg(l, v, t)
    }
    r := expr(l, n)
    return conv(l, r, l.a_ty[n], t)
}

// Comptime value v as a value of type t (wrapping into an optional).
pub const_to :: fn(l: *Lowerer, v: u32, t: u32) -> u32 {
    x := l.c.vals.items[v]
    if bkind(l, t) == .opt {
        if x.kind == .opt_none { return kzero(l, t) }
        if x.kind == .opt_some { return val_reg(l, v, t) }
        return wrap(l, val_reg(l, v, elem(l, t)), t)
    }
    return val_reg(l, v, t)
}

// ---- optionals ---------------------------------------------------------------------------------------

// bool: is optional r (type ot) present?
opt_present :: fn(l: *Lowerer, r: u32, ot: u32) -> u32 {
    switch ir.opt_niche(l.tt, ot) {
    case 1:
        a := extract(l, r, 0, T_U64)
        return op2(l, .ne, T_BOOL, T_U64, a, kint(l, T_U64, 0), 0)
    case 2:
        n := extract(l, r, 16, T_U64)
        return op2(l, .ne, T_BOOL, T_U64, n, kint(l, T_U64, 0xFFFF_FFFF_FFFF_FFFF), 0)
    else:
        return extract(l, r, tsize(l, elem(l, ot)), T_BOOL)
    }
}

opt_payload :: fn(l: *Lowerer, r: u32, ot: u32) -> u32 {
    et := elem(l, ot)
    if ir.opt_niche(l.tt, ot) != 0 { return retype(l, r, et) }
    return extract(l, r, 0, et)
}

// ---- expressions ---------------------------------------------------------------------------------------

// The value of expression n, in its annotated type.
// (l.cnode: the construct being lowered, for site_notes)
expr :: fn(l: *Lowerer, n: u32) -> u32 {
    sv := l.cnode
    l.cnode = n
    r := expr_(l, n)
    l.cnode = sv
    return r
}

expr_ :: fn(l: *Lowerer, n: u32) -> u32 {
    v := l.a_val[n]
    t := l.a_ty[n]
    if known(v) {
        if !l.ct && (t == types.T_TYPE || l.c.vals.items[v].kind == .type_) { panic("lower: internal error (expr)") }
        if l.c.vals.items[v].kind == .type_ { return val_reg(l, v, types.T_TYPE) }
        return val_reg(l, v, t)
    }
    nd := node(l, n)
    if v == check.V_DEFER || t == 0 || types.is_absorbing(l.tt, t) { panic("lower: internal error (expr)") }
    switch nd.kind {
    case .paren:
        return expr(l, nd.a)
    case .insert, .macro_call:
        return expr(l, expansion(l, n))
    case .quote:
        return quote(l, n)
    case .ident:
        return ident(l, n)
    case .unary:
        return unary(l, n, nd)
    case .binary:
        return binary(l, n, nd)
    case .call:
        rl := call(l, n)
        if rl == 0 { return dummy(l) }
        return ir.list_at(l.m, rl, 0)
    case .index:
        bt := l.a_ty[nd.a]
        if bkind(l, bt) == .string { return string_index(l, n, nd) }
        return load_place(l, place(l, n))
    case .deref:
        return load_place(l, place(l, n))
    case .select:
        bt := l.a_ty[nd.a]
        if bt != 0 && !types.is_absorbing(l.tt, bt) {
            k := bkind(l, bt)
            if k == .ptr { k = bkind(l, elem(l, bt)) }
            if k == .union_t { return variant_test(l, n, nd) }
        }
        return load_place(l, place(l, n))
    case .slice_expr:
        return slice_expr(l, n, nd)
    case .composite:
        return composite(l, n, nd)
    else:
        panic("lower: internal error (expr)")
    }
}

// The register of a local symbol (param, binding, register variable,
// named result).
ident :: fn(l: *Lowerer, n: u32) -> u32 {
    s := l.a_sym[n]
    if s == 0 { panic("lower: internal error (ident)") }
    sy := l.c.syms.items[s]
    switch sy.kind {
    case .var_:
        bo := l.symbox.items[cast(int, s)]
        if bo != 0 {
            fr := kframe(l, ptr_to(l, sy.ty), bo - 1)
            d := new_reg(l, sy.ty)
            emit(l, Ins.{ op = .load, ty = sy.ty, dst = d, a = fr, b = 0 })
            return d
        }
        r := l.symreg.items[cast(int, s)]
        if r == 0 { panic("lower: internal error (ident)") }
        return r
    case .param, .binding, .result_:
        r := l.symreg.items[cast(int, s)]
        if r == 0 { panic("lower: internal error (ident)") }
        return r
    else:
        panic("lower: internal error (ident)")
    }
}

// ---- places (ir.md §5 Places) -----------------------------------------------------------------

P_BLANK :: 0
P_REG   :: 1    // a variable's register (+ constant offset; writable with insert)
P_VAL   :: 2    // a value in a register (read only)
P_MEM   :: 3    // memory: a base reference + pending index steps + constant offset

Step :: struct {
    pre:    i64     // offset added before the step
    idx:    u32     // index register
    len:    i64     // static length, or -1: the len of register lenreg
    lenreg: u32
    ety:    u32     // element type
    tok:    u32     // site token
}

pub Place :: struct {
    kind:  int
    reg:   u32
    off:   i64
    ty:    u32
    frame: bool     // the base is this invocation's boxes: no generation check
    n:     int
    st:    [4]Step
    tok:   u32      // first token of the place expression
}

// The place denoted by expression n (any expression: values become P_VAL).
place :: fn(l: *Lowerer, n: u32) -> Place {
    sv := l.cnode
    l.cnode = n
    r := place_(l, n)
    l.cnode = sv
    return r
}

place_ :: fn(l: *Lowerer, n: u32) -> Place {
    t := l.a_ty[n]
    nd := node(l, n)
    if known(l.a_val[n]) {
        return Place.{ kind = P_VAL, reg = expr(l, n), ty = t, tok = first_tok(l, n) }
    }
    switch nd.kind {
    case .paren:
        p := place(l, nd.a)
        if p.kind == P_REG { p.kind = P_VAL }
        return p
    case .insert, .macro_call:
        return place(l, expansion(l, n))
    case .ident:
        s := l.a_sym[n]
        if s != 0 && l.c.syms.items[s].kind == .var_ {
            sy := l.c.syms.items[s]
            bo := l.symbox.items[cast(int, s)]
            if bo != 0 {
                return Place.{ kind = P_MEM, reg = kframe(l, ptr_to(l, sy.ty), bo - 1), ty = sy.ty, frame = true, tok = nd.tok }
            }
            return Place.{ kind = P_REG, reg = l.symreg.items[cast(int, s)], ty = sy.ty, tok = nd.tok }
        }
        return Place.{ kind = P_VAL, reg = expr(l, n), ty = t, tok = nd.tok }
    case .select:
        bt := l.a_ty[nd.a]
        if bt == 0 || types.is_absorbing(l.tt, bt) || l.a_sym[n] != 0 && node(l, nd.a).kind == .ident && l.a_ty[nd.a] == 0 {
            return Place.{ kind = P_VAL, reg = expr(l, n), ty = t, tok = first_tok(l, n) }
        }
        st := bt
        via := false
        if bkind(l, bt) == .ptr {
            st = elem(l, bt)
            via = true
        }
        sb := types.base(l.tt, st)
        if types.kind(l.tt, sb) != .struct_t {
            return Place.{ kind = P_VAL, reg = expr(l, n), ty = t, tok = first_tok(l, n) }
        }
        fi := types.find_field(l.tt, sb, l.toks[nd.tok].aux)
        fd := types.field(l.tt, sb, fi).*
        if via {
            pv := expr(l, nd.a)
            return Place.{ kind = P_MEM, reg = pv, off = fd.off, ty = fd.ty, tok = first_tok(l, n) }
        }
        p := place(l, nd.a)
        p.off += fd.off
        p.ty = fd.ty
        return p
    case .deref:
        pv := expr(l, nd.a)
        return Place.{ kind = P_MEM, reg = pv, ty = t, tok = first_tok(l, n) }
    case .index:
        return index_place(l, n, nd)
    else:
        return Place.{ kind = P_VAL, reg = expr(l, n), ty = t, tok = first_tok(l, n) }
    }
}

index_place :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> Place {
    t := l.a_ty[n]
    bt := l.a_ty[nd.a]
    k := bkind(l, bt)
    tok := first_tok(l, n)
    switch k {
    case .array:
        p := place(l, nd.a)
        idx := expr(l, nd.b)
        alen := types.get(l.tt, types.base(l.tt, bt)).len
        if p.kind != P_MEM {
            // an array value in a register: checked now
            arr := load_place(l, p)
            emit(l, Ins.{ op = .chkbounds, ty = reg_ty(l, idx), a = idx, b = kint(l, T_INT, cast(u64, alen)), site = site(l, .bounds, tok, 0) })
            d := new_reg(l, t)
            emit(l, Ins.{ op = .extracti, ty = t, dst = d, a = arr, b = idx })
            return Place.{ kind = P_VAL, reg = d, ty = t, tok = tok }
        }
        add_step(l, &p, Step.{ idx = idx, len = alen, ety = t, tok = tok })
        p.ty = t
        return p
    case .slice:
        sv := expr(l, nd.a)
        idx := expr(l, nd.b)
        p := Place.{ kind = P_MEM, reg = sv, ty = t, tok = tok }
        add_step(l, &p, Step.{ idx = idx, len = -1, lenreg = sv, ety = t, tok = tok })
        return p
    case .ptr:
        pv := expr(l, nd.a)
        idx := expr(l, nd.b)
        at := types.base(l.tt, elem(l, bt))
        p := Place.{ kind = P_MEM, reg = pv, ty = t, tok = tok }
        add_step(l, &p, Step.{ idx = idx, len = types.get(l.tt, at).len, ety = t, tok = tok })
        return p
    else:
        panic("lower: internal error (index_place)")
    }
}

add_step :: fn(l: *Lowerer, p: *Place, s: Step) {
    if p.n == 4 {
        r := resolve(l, p)
        p.reg = r
        p.off = 0
        p.n = 0
    }
    st := s
    st.pre = p.off
    p.off = 0
    p.st[p.n] = st
    p.n += 1
}

// Resolves the pending steps of a memory place (bounds checks, refidx);
// returns the reference the remaining constant offset p.off applies to.
resolve :: fn(l: *Lowerer, p: *Place) -> u32 {
    cur := p.reg
    for i in 0..p.n {
        s := p.st[i]
        lenr: u32 = 0
        if s.len < 0 {
            lenr = extract(l, s.lenreg, 16, T_INT)
        } else {
            lenr = kint(l, T_INT, cast(u64, s.len))
        }
        emit(l, Ins.{ op = .chkbounds, ty = reg_ty(l, s.idx), a = s.idx, b = lenr, site = site(l, .bounds, s.tok, 0) })
        if s.pre != 0 {
            d := new_reg(l, ptr_to(l, types.T_U8))
            emit(l, Ins.{ op = .refoff, ty = reg_ty(l, d), dst = d, a = cur, b = cast(u32, s.pre) })
            cur = d
        }
        d := new_reg(l, ptr_to(l, s.ety))
        emit(l, Ins.{ op = .refidx, ty = reg_ty(l, d), dst = d, a = cur, b = s.idx })
        cur = d
    }
    p.n = 0
    p.reg = cur
    return cur
}

load_place :: fn(l: *Lowerer, p0: Place) -> u32 {
    p := p0
    if p.kind == P_REG || p.kind == P_VAL { return extract(l, p.reg, p.off, p.ty) }
    ref := resolve(l, &p)
    if !p.frame { emit(l, Ins.{ op = .chkgen, ty = reg_ty(l, ref), a = ref, site = site(l, .stale, p.tok, 0) }) }
    d := new_reg(l, p.ty)
    emit(l, Ins.{ op = .load, ty = p.ty, dst = d, a = ref, b = cast(u32, p.off) })
    return d
}

store_place :: fn(l: *Lowerer, p0: Place, v: u32) {
    p := p0
    switch p.kind {
    case P_BLANK:
    case P_REG:
        if p.off == 0 && reg_ty(l, p.reg) == p.ty {
            assign_reg(l, p.reg, v)
        } else {
            insert(l, p.reg, p.off, v)
        }
    case P_MEM:
        ref := resolve(l, &p)
        if !p.frame { emit(l, Ins.{ op = .chkgen, ty = reg_ty(l, ref), a = ref, site = site(l, .stale, p.tok, 0) }) }
        emit(l, Ins.{ op = .store, ty = p.ty, a = ref, b = cast(u32, p.off), c = v })
    else:
        panic("lower: internal error (store_place)")
    }
}

// A reference to the place (of type *p.ty); no generation check
// (mem.check.derive).
addr_place :: fn(l: *Lowerer, p0: Place) -> u32 {
    p := p0
    if p.kind != P_MEM { panic("lower: internal error (addr_place)") }
    ref := resolve(l, &p)
    pt := ptr_to(l, p.ty)
    if p.off == 0 && reg_ty(l, ref) == pt { return ref }
    d := new_reg(l, pt)
    emit(l, Ins.{ op = .refoff, ty = pt, dst = d, a = ref, b = cast(u32, p.off) })
    return d
}

// s[i] of a string: bounds, generation check, the byte.
string_index :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    tok := first_tok(l, n)
    s := expr(l, nd.a)
    idx := expr(l, nd.b)
    ln := extract(l, s, 16, T_INT)
    emit(l, Ins.{ op = .chkbounds, ty = reg_ty(l, idx), a = idx, b = ln, site = site(l, .bounds, tok, 0) })
    emit(l, Ins.{ op = .chkgen, ty = T_STRING, a = s, site = site(l, .stale, tok, 0) })
    pr := new_reg(l, ptr_to(l, T_U8))
    emit(l, Ins.{ op = .refidx, ty = reg_ty(l, pr), dst = pr, a = s, b = idx })
    d := new_reg(l, T_U8)
    emit(l, Ins.{ op = .load, ty = T_U8, dst = d, a = pr, b = 0 })
    return d
}

// `u.v` of a union (or *union): ?T, present when the tag is v.
variant_test :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    ot := l.a_ty[n]
    bt := l.a_ty[nd.a]
    uv: u32 = 0
    ut := bt
    if bkind(l, bt) == .ptr {
        ut = elem(l, bt)
        p := Place.{ kind = P_MEM, reg = expr(l, nd.a), ty = ut, tok = first_tok(l, n) }
        uv = load_place(l, p)
    } else {
        uv = expr(l, nd.a)
    }
    ub := types.base(l.tt, ut)
    vi := types.find_variant(l.tt, ub, l.toks[nd.tok].aux)
    vt := types.variant(l.tt, ub, vi).ty
    tagt := T_U8
    if ir.union_tag_size(l.tt, ub) == 2 { tagt = types.T_U16 }
    tag := extract(l, uv, 0, tagt)
    is := op2(l, .eq, T_BOOL, tagt, tag, kint(l, tagt, cast(u64, vi)), 0)
    d := new_reg(l, ot)
    yes := new_block(l)
    no := new_block(l)
    join := new_block(l)
    br(l, is, yes, no)
    set_block(l, yes)
    pv := extract(l, uv, ir.union_payload_off(l.tt, ub), vt)
    mov(l, d, wrap(l, pv, ot))
    jmp(l, join)
    set_block(l, no)
    mov(l, d, kzero(l, ot))
    jmp(l, join)
    set_block(l, join)
    return d
}

// lo..hi of a string, slice, array place or *[N]T.
slice_expr :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    tok := first_tok(l, n)
    rt := l.a_ty[n]
    bt := l.a_ty[nd.a]
    k := bkind(l, bt)
    base: u32 = 0
    ln: u32 = 0
    if k == .array {
        base = addr_place(l, place(l, nd.a))
        ln = kint(l, T_INT, cast(u64, types.get(l.tt, types.base(l.tt, bt)).len))
    } else if k == .ptr {
        base = expr(l, nd.a)
        ln = kint(l, T_INT, cast(u64, types.get(l.tt, types.base(l.tt, elem(l, bt))).len))
    } else {
        base = expr(l, nd.a)
        ln = extract(l, base, 16, T_INT)
    }
    lo := kint(l, T_INT, 0)
    if nd.b != 0 { lo = expr(l, nd.b) }
    hi := ln
    if nd.c != 0 { hi = expr(l, nd.c) }
    emit(l, Ins.{ op = .chkslice, ty = T_INT, a = lo, b = hi, c = ln, site = site(l, .bounds, tok, 0) })
    if k == .string && types.base(l.tt, bt) != types.T_BYTES {
        if nd.b != 0 { emit(l, Ins.{ op = .chkstrb, ty = T_STRING, a = base, b = lo, site = site(l, .strb, tok, 0) }) }
        if nd.c != 0 { emit(l, Ins.{ op = .chkstrb, ty = T_STRING, a = base, b = hi, site = site(l, .strb, tok, 0) }) }
    }
    d := new_reg(l, rt)
    emit(l, Ins.{ op = .subslice, ty = rt, dst = d, a = base, b = lo, c = hi })
    return d
}

// ---- composite literals and variant constructors ----------------------------------------------------

composite :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    t := l.a_ty[n]
    lt := t
    if bkind(l, t) == .opt && nd.a == 0 { lt = elem(l, t) }
    bt := types.base(l.tt, lt)
    d := fresh_zero(l, lt)
    if types.kind(l.tt, bt) == .struct_t {
        for el in list_items(l, nd.b) {
            en := node(l, el)
            fi := types.find_field(l.tt, bt, l.toks[en.tok].aux)
            fd := types.field(l.tt, bt, fi).*
            insert(l, d, fd.off, expr_to(l, en.a, fd.ty))
        }
    } else if types.kind(l.tt, bt) == .array {
        et := types.get(l.tt, bt).elem
        es := tsize(l, et)
        i: i64 = 0
        for el in list_items(l, nd.b) {
            insert(l, d, i * es, expr_to(l, el, et))
            i += 1
        }
    } else if list_len(l, nd.b) != 0 {
        panic("lower: internal error (composite)")
    }
    if lt != t { return wrap(l, d, t) }
    return d
}

// U.v(payload) / .v(payload).
construct :: fn(l: *Lowerer, n: u32, nd: ast.Node, ut: u32) -> u32 {
    ub := types.base(l.tt, ut)
    cn := node(l, nd.a)
    nt := cn.tok
    if cn.kind == .implicit_sel { nt = cn.a }
    vi := types.find_variant(l.tt, ub, l.toks[nt].aux)
    vt := types.variant(l.tt, ub, vi).ty
    pv := expr_to(l, list_at(l, nd.b, 0), vt)
    d := fresh_zero(l, ut)
    tagt := T_U8
    if ir.union_tag_size(l.tt, ub) == 2 { tagt = types.T_U16 }
    insert(l, d, 0, kint(l, tagt, cast(u64, vi)))
    insert(l, d, ir.union_payload_off(l.tt, ub), pv)
    return d
}

// ---- operators ------------------------------------------------------------------------------------------

unary :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    t := l.a_ty[n]
    switch nd.op {
    case .amp:
        return addr_place(l, place(l, nd.a))
    case .minus:
        x := expr(l, nd.a)
        if ir.class(l.tt, t) == .float_ { return op1(l, .neg, t, x, 0) }
        return op1(l, .neg, t, x, site(l, .overflow, nd.tok, ir.OPK_NEG))
    case .bang:
        return op1(l, .lnot, t, expr(l, nd.a), 0)
    else:
        return op1(l, .not, t, expr(l, nd.a), 0)
    }
}

is_cmp :: fn(op: lex.Tok) -> bool {
    return op == .eq || op == .ne || op == .lt || op == .le || op == .gt || op == .ge
}

cmp_op :: fn(op: lex.Tok) -> Op {
    switch op {
    case .eq: return .eq
    case .ne: return .ne
    case .lt: return .lt
    case .le: return .le
    case .gt: return .gt
    else: return .ge
    }
}

is_none :: fn(l: *Lowerer, n: u32) -> bool {
    nd := node(l, n)
    if nd.kind == .paren { return is_none(l, nd.a) }
    return nd.kind == .none_lit
}

binary :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    op := nd.op
    if op == .andand || op == .oror {
        d := new_reg(l, T_BOOL)
        tb := new_block(l)
        fb := new_block(l)
        join := new_block(l)
        cond(l, n, tb, fb)
        set_block(l, tb)
        mov(l, d, kint(l, T_BOOL, 1))
        jmp(l, join)
        set_block(l, fb)
        mov(l, d, kint(l, T_BOOL, 0))
        jmp(l, join)
        set_block(l, join)
        return d
    }
    if (op == .eq || op == .ne) && (is_none(l, nd.a) || is_none(l, nd.b)) {
        other := nd.a
        if is_none(l, nd.a) { other = nd.b }
        ot := l.a_ty[other]
        pr := opt_present(l, expr(l, other), ot)
        if op == .ne { return pr }
        return op1(l, .lnot, T_BOOL, pr, 0)
    }
    tok := first_tok(l, n)
    if is_cmp(op) {
        ot := l.a_ty[nd.a]
        x := expr(l, nd.a)
        y := expr_to(l, nd.b, ot)
        s: u32 = 0
        if bkind(l, ot) == .string && (op == .eq || op == .ne) { s = site(l, .stale, tok, 0) }
        if bkind(l, ot) == .struct_t {
            // StaticId (ct.registry.opaque): its number
            x = extract(l, x, 0, T_U32)
            y = extract(l, y, 0, T_U32)
            ot = T_U32
        }
        return op2(l, cmp_op(op), T_BOOL, ot, x, y, s)
    }
    t := l.a_ty[n]
    x := expr(l, nd.a)
    if op == .shl || op == .shr {
        y := expr(l, nd.b)
        o: Op = .shl
        if op == .shr { o = .shr }
        return op2(l, o, t, t, x, y, site(l, .shift, tok, 0))
    }
    y := expr_to(l, nd.b, t)
    return arith(l, op, t, x, y, tok)
}

// x OP y in type t; checks are located at token tok.
arith :: fn(l: *Lowerer, op: lex.Tok, t: u32, x: u32, y: u32, tok: u32) -> u32 {
    isf := ir.class(l.tt, t) == .float_
    switch op {
    case .plus, .plus_assign:
        if isf { return op2(l, .add, t, t, x, y, 0) }
        return op2(l, .add, t, t, x, y, site(l, .overflow, tok, ir.OPK_ADD))
    case .minus, .minus_assign:
        if isf { return op2(l, .sub, t, t, x, y, 0) }
        return op2(l, .sub, t, t, x, y, site(l, .overflow, tok, ir.OPK_SUB))
    case .star, .star_assign:
        if isf { return op2(l, .mul, t, t, x, y, 0) }
        return op2(l, .mul, t, t, x, y, site(l, .overflow, tok, ir.OPK_MUL))
    case .slash, .slash_assign:
        if isf { return op2(l, .div, t, t, x, y, 0) }
        return op2(l, .div, t, t, x, y, site(l, .division, tok, ir.OPK_DIV))
    case .percent, .percent_assign:
        return op2(l, .rem, t, t, x, y, site(l, .division, tok, ir.OPK_REM))
    case .plus_wrap, .plus_wrap_assign: return op2(l, .addw, t, t, x, y, 0)
    case .minus_wrap, .minus_wrap_assign: return op2(l, .subw, t, t, x, y, 0)
    case .star_wrap, .star_wrap_assign: return op2(l, .mulw, t, t, x, y, 0)
    case .amp, .amp_assign: return op2(l, .and_, t, t, x, y, 0)
    case .pipe, .pipe_assign: return op2(l, .or_, t, t, x, y, 0)
    case .caret, .caret_assign: return op2(l, .xor, t, t, x, y, 0)
    case .shl, .shl_assign: return op2(l, .shl, t, t, x, y, site(l, .shift, tok, 0))
    case .shr, .shr_assign: return op2(l, .shr, t, t, x, y, site(l, .shift, tok, 0))
    else:
        panic("lower: internal error (arith)")
    }
}

// Branches on boolean expression n: to tb if true, else fb.
cond :: fn(l: *Lowerer, n: u32, tb: u32, fb: u32) {
    sv := l.cnode
    l.cnode = n
    cond_(l, n, tb, fb)
    l.cnode = sv
}

cond_ :: fn(l: *Lowerer, n: u32, tb: u32, fb: u32) {
    v := l.a_val[n]
    if known(v) {
        if l.c.vals.items[v].bits != 0 { jmp(l, tb) } else { jmp(l, fb) }
        return
    }
    nd := node(l, n)
    if nd.kind == .paren {
        cond(l, nd.a, tb, fb)
        return
    }
    if nd.kind == .unary && nd.op == .bang {
        cond(l, nd.a, fb, tb)
        return
    }
    if nd.kind == .binary && nd.op == .andand {
        mid := new_block(l)
        cond(l, nd.a, mid, fb)
        set_block(l, mid)
        cond(l, nd.b, tb, fb)
        return
    }
    if nd.kind == .binary && nd.op == .oror {
        mid := new_block(l)
        cond(l, nd.a, tb, mid)
        set_block(l, mid)
        cond(l, nd.b, tb, fb)
        return
    }
    c := expr(l, n)
    br(l, c, tb, fb)
}

// ---- calls ----------------------------------------------------------------------------------------------------

// Lowers call n; returns the list of its result registers (0: none).
call :: fn(l: *Lowerer, n: u32) -> u32 { return call_m(l, n, LC_PLAIN) }

// How a call receives its detail result (spec §10.5): not at all; as one
// more value at the end of the result list (err.detail.bind); or by
// passing this invocation's detail slot on (err.detail.forward, with
// identical detail types).
LC_PLAIN   : int : 0
LC_DETAIL  : int : 1
LC_FORWARD : int : 2

// The detail type of error function type ft (NoDetail for a plain Error).
ldetail :: fn(l: *Lowerer, ft: u32) -> u32 {
    d := types.detail(l.tt, ft)
    if d != 0 { return d }
    return check.nodetail_type(l.c)
}

// Do invocations of function type ft have a detail slot (a detail type
// with a size)?
has_slot :: fn(l: *Lowerer, ft: u32) -> bool {
    if ft == 0 { return false }
    d := types.detail(l.tt, ft)
    return d != 0 && tsize(l, d) > 0
}

// The callee type of call node n when it is an ordinary call of an error
// function, else 0.
unparen :: fn(l: *Lowerer, n: u32) -> u32 {
    k := n
    while true {
        kd := node(l, k).kind
        if kd == .paren {
            k = node(l, k).a
        } else if kd == .macro_call || kd == .insert {
            k = expansion(l, k)
        } else {
            return k
        }
    }
    return k
}

// The root of the expansion of invocation or #insert n.
expansion :: fn(l: *Lowerer, n: u32) -> u32 {
    r := check.expansion(l.c, l.file, n, l.inst)
    if r == 0 { panic("lower: internal error (expansion)") }
    return r
}

call_ftype :: fn(l: *Lowerer, n: u32) -> u32 {
    nd := node(l, n)
    if nd.kind != .call { return 0 }
    ct := l.a_ty[nd.a]
    if ct == 0 || types.is_absorbing(l.tt, ct) || types.kind(l.tt, ct) != .func { return 0 }
    cs := l.a_sym[nd.a]
    if cs != 0 && l.c.syms.items[cs].kind == .builtin { return 0 }
    return ct
}

call_m :: fn(l: *Lowerer, n: u32, mode: int) -> u32 {
    if node(l, n).kind == .macro_call || node(l, n).kind == .insert { return call_m(l, expansion(l, n), mode) }
    nd := node(l, n)
    cn := node(l, nd.a)
    tok := first_tok(l, n)
    ct := l.a_ty[nd.a]
    if cn.kind == .implicit_sel || ct != 0 && !types.is_absorbing(l.tt, ct) && bkind(l, ct) == .union_t {
        ut := l.a_ty[n]
        if bkind(l, ut) == .opt { ut = elem(l, ut) }
        d := construct(l, n, nd, ut)
        if ut != l.a_ty[n] { d = wrap(l, d, l.a_ty[n]) }
        return one(l, d)
    }
    cs := l.a_sym[nd.a]
    if cs != 0 && l.c.syms.items[cs].kind == .builtin { return builtin(l, n, nd, cast(check.B, l.c.syms.items[cs].aux)) }
    if cs != 0 && l.c.syms.items[cs].flags & check.S_GENERIC != 0 {
        fi := cast(int, l.c.syms.items[cs].aux)
        cf := l.c.fns.items[fi]
        if modpath(l, cf.module) == "std/raw" { return raw_call(l, n, nd, ir.raw_intrin(sym_name(l, cf.sym))) }
        if modpath(l, cf.module) == "std/ast" {
            nm := sym_name(l, cf.sym)
            if nm == "type_tag" { return tag_call(l, n, nd, 0) }
            if nm == "field_tag" { return tag_call(l, n, nd, 1) }
            if nm == "member_tag" { return tag_call(l, n, nd, 2) }
            if nm == "variant_tag" { return tag_call(l, n, nd, 3) }
            return value_call(l, n, nd)
        }
        if modpath(l, cf.module) == "std/lint" && sym_name(l, cf.sym) == "tag" { return tag_call(l, n, nd, 4) }
        // an instantiation: the checker put its function value on the callee
        iv := l.a_val[nd.a]
        if !known(iv) || l.c.vals.items[iv].kind != .fn_ { panic("lower: internal error (call_m)") }
    }
    if ct == 0 || types.is_absorbing(l.tt, ct) || types.kind(l.tt, ct) != .func { panic("lower: internal error (call_m)") }
    // a direct call: the callee's value is a known function
    cv := l.a_val[nd.a]
    direct := -1
    if known(cv) && l.c.vals.items[cv].kind == .fn_ { direct = cast(int, l.c.vals.items[cv].bits) }
    fnreg: u32 = 0
    if direct >= 0 {
        cf := l.c.fns.items[direct]
        mp := modpath(l, cf.module)
        if mp == "std/raw" && cf.sym != 0 {
            k := ir.raw_intrin(sym_name(l, cf.sym))
            if k != .none_ { return raw_call(l, n, nd, k) }
            // raw.syscall: a call that traps except on the linux targets (std.raw.syscall)
            if l.platform && l.c.opt.target == "linux-aarch64" && sym_name(l, cf.sym) == "syscall" {
                return raw_call(l, n, nd, .syscall)
            }
        }
        if mp == "std/prof" && cf.sym != 0 {
            nm := sym_name(l, cf.sym)
            if nm == "now" || nm == "record" { return prof_call(l, n, nd, ct, nm == "now") }
        }
        if l.platform && mp == "std/rt" && cf.sym != 0 {
            k := ir.rt_intrin(sym_name(l, cf.sym))
            if k != .none_ { return raw_call(l, n, nd, k) }
        }
        if cf.flags & check.F_FOREIGN != 0 { return foreign_call(l, n, nd, ct, cf) }
    } else {
        fnreg = expr(l, nd.a)
    }
    args: u32 = 0
    if direct >= 0 && l.c.fns.items[direct].flags & check.F_INST != 0 {
        args = inst_args(l, nd, ct, l.c.fns.items[direct])
    } else {
        args = call_args(l, nd, ct)
    }
    nr := types.nresults(l.tt, ct)
    start := l.scratch.n
    for i in 0..nr { vec.push(&l.scratch, l.a, new_reg(l, types.result(l.tt, ct, i))) }
    fl: u8 = 0
    if mode == LC_DETAIL && has_slot(l, ct) {
        vec.push(&l.scratch, l.a, new_reg(l, ldetail(l, ct)))
        fl = ir.IRI_DETAIL
    } else if mode == LC_FORWARD && has_slot(l, ct) && has_slot(l, l.ftype) {
        fl = ir.IRI_DFWD
    }
    rl := ir.list(l.m, l.scratch.items[start..l.scratch.n])
    s := site(l, .call, tok, 0)
    if direct >= 0 {
        emit(l, Ins.{ op = .call, flags = fl, ty = ct, dst = rl, a = func_of(l, direct), b = args, site = s })
    } else {
        emit(l, Ins.{ op = .calli, flags = fl, ty = ct, dst = rl, a = fnreg, b = args, site = s })
    }
    if mode == LC_DETAIL && fl == 0 {
        // no slot: the detail is the zero value of a zero-size type
        vec.push(&l.scratch, l.a, fresh_zero(l, ldetail(l, ct)))
        rl = ir.list(l.m, l.scratch.items[start..l.scratch.n])
    }
    l.scratch.n = start
    return rl
}

// A one-element result list.
one :: fn(l: *Lowerer, r: u32) -> u32 {
    x := [1]u32.{ r }
    return ir.list(l.m, x[..])
}

// The argument list of a call of function type ft (conversions, variadic
// arguments in a per-call-site box array, ..any boxing).
call_args :: fn(l: *Lowerer, nd: ast.Node, ft: u32) -> u32 {
    np := types.nparams(l.tt, ft)
    variadic := types.is_variadic(l.tt, ft)
    fixed := np
    if variadic { fixed = np - 1 }
    na := list_len(l, nd.b)
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    for i in 0..fixed { vec.push(&regs, l.a, expr_to(l, list_at(l, nd.b, i), types.param(l.tt, ft, i))) }
    if variadic {
        st := types.param(l.tt, ft, np - 1)
        if na == np && node(l, list_at(l, nd.b, na - 1)).kind == .spread {
            vec.push(&regs, l.a, expr_to(l, node(l, list_at(l, nd.b, na - 1)).a, st))
        } else {
            vec.push(&regs, l.a, var_slice(l, nd, fixed, na, st))
        }
    }
    return ir.list(l.m, vec.view(&regs))
}

// The argument list of a call of instantiation cf (full signature ft):
// the arguments of its $ parameters are not passed (they are constants
// of the instantiation).
inst_args :: fn(l: *Lowerer, nd: ast.Node, ft: u32, cf: check.Func) -> u32 {
    fl := &l.c.prog.files.items[cf.file]
    gt := &fl.parsed.tree
    fe := gt.nodes.items[cf.node]
    np := types.nparams(l.tt, ft)
    variadic := types.is_variadic(l.tt, ft)
    fixed := np
    if variadic { fixed = np - 1 }
    na := list_len(l, nd.b)
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    for i in 0..fixed {
        if gt.nodes.items[ast.list_at(gt, fe.a, i)].flags & ast.DOLLAR != 0 { continue }
        vec.push(&regs, l.a, expr_to(l, list_at(l, nd.b, i), types.param(l.tt, ft, i)))
    }
    if variadic {
        st := types.param(l.tt, ft, np - 1)
        if na == np && node(l, list_at(l, nd.b, na - 1)).kind == .spread {
            vec.push(&regs, l.a, expr_to(l, node(l, list_at(l, nd.b, na - 1)).a, st))
        } else {
            vec.push(&regs, l.a, var_slice(l, nd, fixed, na, st))
        }
    }
    return ir.list(l.m, vec.view(&regs))
}

// The slice of the listed variadic arguments from..na of a call (type st).
var_slice :: fn(l: *Lowerer, nd: ast.Node, from: int, na: int, st: u32) -> u32 {
    k := na - from
    if k <= 0 { return kzero(l, st) }
    et := elem(l, st)
    es := tsize(l, et)
    at := types.array(l.tt, et, cast(i64, k))
    bo := alloc_box(l, es * cast(i64, k), ir.align(l.tt, et))
    base := kframe(l, ptr_to(l, at), bo)
    for j in 0..k {
        arg := list_at(l, nd.b, from + j)
        v: u32 = 0
        if et == T_ANY { v = any_arg(l, arg) } else { v = expr_to(l, arg, et) }
        emit(l, Ins.{ op = .store, ty = et, a = base, b = cast(u32, cast(i64, j) * es), c = v })
    }
    d := new_reg(l, st)
    emit(l, Ins.{ op = .subslice, ty = st, dst = d, a = base, b = kint(l, T_INT, 0), c = kint(l, T_INT, cast(u64, k)) })
    return d
}

// An argument for a ..any parameter: copied into its own box (fn.variadic.any).
any_arg :: fn(l: *Lowerer, arg: u32) -> u32 {
    t := l.a_ty[arg]
    if t == T_ANY { return expr(l, arg) }
    v := expr(l, arg)
    bo := alloc_box(l, tsize(l, t), ir.align(l.tt, t))
    p := kframe(l, ptr_to(l, t), bo)
    emit(l, Ins.{ op = .store, ty = t, a = p, b = 0, c = v })
    d := new_reg(l, T_ANY)
    emit(l, Ins.{ op = .mkany, ty = T_ANY, dst = d, a = p, b = tid_of(l, t) })
    return d
}

// A call of a std/raw function or of a platform primitive of std/rt: an
// intrinsic; $T is the type argument or the type of the generic value
// argument.
raw_call :: fn(l: *Lowerer, n: u32, nd: ast.Node, k: ir.Intrin) -> u32 {
    if k == .none_ { panic("lower: internal error (raw_call)") }
    targ: u32 = 0
    first := 0
    switch k {
    case .load, .make_ptr, .make_slice:
        a0 := list_at(l, nd.b, 0)
        if known(l.a_val[a0]) && l.c.vals.items[l.a_val[a0]].kind == .type_ { targ = cast(u32, l.c.vals.items[l.a_val[a0]].bits) }
        first = 1
    case .store:
        targ = l.a_ty[list_at(l, nd.b, 1)]
    case .block_of, .slice_block:
        targ = elem(l, l.a_ty[list_at(l, nd.b, 0)])
    else:
    }
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    na := list_len(l, nd.b)
    for i in first..na { vec.push(&regs, l.a, expr(l, list_at(l, nd.b, i))) }
    args := ir.list(l.m, vec.view(&regs))
    rl: u32 = 0
    rt := l.a_ty[n]
    if rt != 0 && !types.is_absorbing(l.tt, rt) && k != .store && k != .copy && k != .fill && k != .init_header &&
       k != .set_tp && k != .ctx_restore {
        rl = one(l, new_reg(l, rt))
    }
    emit(l, Ins.{ op = .intrin, ty = targ, dst = rl, a = cast(u32, k), b = args, site = site(l, .call, first_tok(l, n), 0) })
    return rl
}

// A call of prof.now or prof.record (spec §23.9, ir.md §4.8): the
// runtime's clock and event buffer.  The arguments are evaluated as for
// any call; without instrumentation (instr.off.nothing) and at compile
// time (instr.ct) a stamp is zero and nothing is recorded.
prof_call :: fn(l: *Lowerer, n: u32, nd: ast.Node, ft: u32, is_now: bool) -> u32 {
    if is_now {
        d := fresh_zero(l, l.a_ty[n])
        if l.instrument {
            t := new_reg(l, T_INT)
            emit(l, Ins.{ op = .intrin, dst = one(l, t), a = cast(u32, ir.Intrin.prof_now), b = ir.list(l.m, []u32.{}) })
            insert(l, d, 0, t)
        }
        return one(l, d)
    }
    r: [4]u32
    for i in 0..4 { r[i] = expr_to(l, arg(l, nd, i), types.param(l.tt, ft, i)) }
    if !l.instrument { return 0 }
    r[0] = op1(l, .cast_, T_INT, r[0], 0)
    r[1] = op1(l, .cast_, T_INT, extract(l, r[1], 0, T_U32), 0)
    r[2] = extract(l, r[2], 0, T_INT)
    emit(l, Ins.{ op = .intrin, a = cast(u32, ir.Intrin.prof_record), b = ir.list(l.m, r[..]) })
    return 0
}

foreign_call :: fn(l: *Lowerer, n: u32, nd: ast.Node, ft: u32, cf: check.Func) -> u32 {
    fl := &l.c.prog.files.items[cf.file]
    fnode := fl.parsed.tree.nodes.items[cf.node]
    name := lex.string_value(&fl.lexed, fnode.a)
    // a "lib:" prefix is ignored
    for i in 0..len(name) {
        if name[i] == ':' {
            name = name[i + 1..]
            break
        }
    }
    args := call_args(l, nd, ft)
    nr := types.nresults(l.tt, ft)
    rl: u32 = 0
    if nr == 1 { rl = one(l, new_reg(l, types.result(l.tt, ft, 0))) }
    emit(l, Ins.{ op = .callf, ty = ft, dst = rl, a = ir.data_string(l.m, name), c = cast(u32, len(name)), b = args,
        site = site(l, .call, first_tok(l, n), 0) })
    return rl
}

// ---- builtins (Appendix A) -------------------------------------------------------------------------------------

arg :: fn(l: *Lowerer, nd: ast.Node, i: int) -> u32 { return list_at(l, nd.b, i) }

// The StaticId with number r (a u32 register).
staticid_of :: fn(l: *Lowerer, r: u32) -> u32 {
    d := fresh_zero(l, check.staticid_type(l.c))
    insert(l, d, 0, r)
    return d
}

// The number of the static id of registry entry e (ct.registry.order):
// after checking, the id assigned to it; at compile time e + 1, with its
// key in the module's key table.
static_number :: fn(l: *Lowerer, e: int) -> u32 {
    if !l.ct { return l.c.statics.items[e].id }
    while l.m.keys.n <= e + 1 {
        b := check.static_key_text(l.c, l.m.keys.n - 1)
        vec.push(&l.m.keys, l.a, ir.Span.{ off = ir.data_str(l.m, b), len = cast(u32, len(b)) })
    }
    return cast(u32, e + 1)
}

type_arg :: fn(l: *Lowerer, nd: ast.Node, i: int) -> u32 {
    v := l.a_val[arg(l, nd, i)]
    if !known(v) || l.c.vals.items[v].kind != .type_ { return 0 }
    return cast(u32, l.c.vals.items[v].bits)
}

builtin :: fn(l: *Lowerer, n: u32, nd: ast.Node, b: check.B) -> u32 {
    tok := first_tok(l, n)
    rt := l.a_ty[n]
    switch b {
    case .len:
        x := expr(l, arg(l, nd, 0))
        return one(l, extract(l, x, 16, T_INT))
    case .cast:
        x := expr(l, arg(l, nd, 1))
        ft := l.a_ty[arg(l, nd, 1)]
        if ft == rt { return one(l, x) }
        if is_agg(l, rt) || is_agg(l, ft) || types.base(l.tt, ft) == types.base(l.tt, rt) || bkind(l, ft) == .rawptr || bkind(l, rt) == .rawptr {
            return one(l, retype(l, x, rt))
        }
        return one(l, op1(l, .cast_, rt, x, site(l, .cast, tok, 0)))
    case .truncate:
        return one(l, op1(l, .trunc, rt, expr(l, arg(l, nd, 1)), 0))
    case .bitcast:
        return one(l, op1(l, .bitcast_, rt, expr(l, arg(l, nd, 1)), 0))
    case .to_any:
        p := expr(l, arg(l, nd, 0))
        pt := l.a_ty[arg(l, nd, 0)]
        d := new_reg(l, T_ANY)
        emit(l, Ins.{ op = .mkany, ty = T_ANY, dst = d, a = p, b = tid_of(l, elem(l, pt)) })
        return one(l, d)
    case .from_any:
        t := type_arg(l, nd, 0)
        x := expr(l, arg(l, nd, 1))
        emit(l, Ins.{ op = .chktid, ty = T_ANY, a = x, b = tid_of(l, t), site = site(l, .any_type, tok, 0) })
        return one(l, extract(l, x, 0, rt))
    case .any_is:
        x := expr(l, arg(l, nd, 0))
        t := type_arg(l, nd, 1)
        id := extract(l, x, 16, T_U32)
        return one(l, op2(l, .eq, T_BOOL, T_U32, id, kint(l, T_U32, cast(u64, tid_of(l, t))), 0))
    case .any_id:
        return one(l, extract(l, expr(l, arg(l, nd, 0)), 16, T_U32))
    case .any_type_name:
        id := extract(l, expr(l, arg(l, nd, 0)), 16, T_U32)
        d := new_reg(l, T_STRING)
        emit(l, Ins.{ op = .intrin, dst = one(l, d), a = cast(u32, ir.Intrin.type_name), b = one(l, id) })
        return one(l, d)
    case .static_id:
        r := type_arg(l, nd, 0)
        e := check.static_entry(l.c, r, l.a_val[arg(l, nd, 1)], false)
        if e < 0 { panic("lower: internal error (static_id)") }
        return one(l, staticid_of(l, kint(l, T_U32, cast(u64, static_number(l, e)))))
    case .static_key:
        id := extract(l, expr(l, arg(l, nd, 0)), 0, T_U32)
        d := new_reg(l, T_STRING)
        emit(l, Ins.{ op = .intrin, dst = one(l, d), a = cast(u32, ir.Intrin.static_key), b = one(l, id) })
        return one(l, d)
    case .static_count, .static_at:
        if l.ct {
            // ct.registry.ct: the registries are complete only after checking
            emit(l, Ins.{ op = .trap, site = site(l, .ct_whole, tok, 0) })
            return one(l, fresh_zero(l, rt))
        }
        cnt, base := check.static_range(l.c, type_arg(l, nd, 0))
        if b == .static_count { return one(l, kint(l, T_INT, cast(u64, cnt))) }
        i := expr_to(l, arg(l, nd, 1), T_INT)
        emit(l, Ins.{ op = .chkbounds, ty = T_INT, a = i, b = kint(l, T_INT, cast(u64, cnt)), site = site(l, .bounds, tok, 0) })
        k := op2(l, .addw, T_INT, T_INT, i, kint(l, T_INT, cast(u64, base) + 1), 0)
        return one(l, staticid_of(l, op1(l, .trunc, T_U32, k, 0)))
    case .type_id:
        if l.ct {
            // ct.type_id: type ids are assigned after checking
            emit(l, Ins.{ op = .trap, site = site(l, .ct_whole, tok, 0) })
            return one(l, kint(l, T_U32, 0))
        }
        return one(l, kint(l, T_U32, cast(u64, tid_of(l, type_arg(l, nd, 0)))))
    case .unwrap:
        a0 := arg(l, nd, 0)
        ot := l.a_ty[a0]
        x := expr(l, a0)
        pr := opt_present(l, x, ot)
        emit(l, Ins.{ op = .chk, ty = T_BOOL, a = pr, site = site(l, .unwrap, tok, 0) })
        return one(l, opt_payload(l, x, ot))
    case .min, .max:
        x := expr(l, arg(l, nd, 0))
        y := expr_to(l, arg(l, nd, 1), rt)
        o: Op = .min
        if b == .max { o = .max }
        return one(l, op2(l, o, rt, rt, x, y, 0))
    case .abs:
        x := expr_to(l, arg(l, nd, 0), rt)
        if ir.class(l.tt, rt) == .float_ { return one(l, op1(l, .abs, rt, x, 0)) }
        return one(l, op1(l, .abs, rt, x, site(l, .overflow, tok, ir.OPK_ABS)))
    case .add_checked, .sub_checked, .mul_checked:
        t := l.a_ty[arg(l, nd, 0)]
        x := expr(l, arg(l, nd, 0))
        y := expr_to(l, arg(l, nd, 1), t)
        d := new_reg(l, t)
        okr := new_reg(l, T_BOOL)
        o: Op = .addc
        if b == .sub_checked { o = .subc }
        if b == .mul_checked { o = .mulc }
        emit(l, Ins.{ op = o, ty = t, dst = d, a = x, b = y, c = okr })
        two := [2]u32.{ d, okr }
        return ir.list(l.m, two[..])
    case .error_name, .error_message:
        x := expr_to(l, arg(l, nd, 0), T_ERROR)
        d := new_reg(l, T_STRING)
        k := ir.Intrin.error_name
        if b == .error_message { k = .error_message }
        emit(l, Ins.{ op = .intrin, dst = one(l, d), a = cast(u32, k), b = one(l, x) })
        return one(l, d)
    case .panic:
        m := arg(l, nd, 0)
        msg := lex.string_value(l.lx, node(l, m).tok)
        regs: vec.Vec(u32)
        defer vec.free(&regs, l.a)
        for i in 1..list_len(l, nd.b) { vec.push(&regs, l.a, expr(l, arg(l, nd, i))) }
        s := site(l, .panic_, cn_tok(l, nd), 0)
        set_fmt(l, s, msg)
        emit(l, Ins.{ op = .trap, a = ir.list(l.m, vec.view(&regs)), site = s })
        return 0
    case .size_of, .align_of, .is_zeroable, .type_name, .type_info, .field_info, .member_info, .variant_info,
         .param_info, .result_info:
        // a type value of compile-time-only code, which is lowered only
        // into the compile-time module (ct.only.lowered)
        if !l.ct { panic("lower: internal error (builtin)") }
        k := ir.Intrin.type_info
        switch b {
        case .size_of: k = .type_size
        case .align_of: k = .type_align
        case .is_zeroable: k = .type_zeroable
        case .type_name: k = .type_name
        case .field_info: k = .field_info
        case .member_info: k = .member_info
        case .variant_info: k = .variant_info
        case .param_info: k = .param_info
        case .result_info: k = .result_info
        else:
        }
        regs: vec.Vec(u32)
        defer vec.free(&regs, l.a)
        vec.push(&regs, l.a, expr_to(l, arg(l, nd, 0), types.T_TYPE))
        if list_len(l, nd.b) == 2 { vec.push(&regs, l.a, expr_to(l, arg(l, nd, 1), T_INT)) }
        d := new_reg(l, rt)
        emit(l, Ins.{ op = .intrin, dst = one(l, d), a = cast(u32, k), b = ir.list(l.m, vec.view(&regs)),
            site = site(l, .call, tok, 0) })
        return one(l, d)
    case .old:
        for i in 0..l.olds.n / 2 {
            if l.olds.items[2 * i] == n { return one(l, l.olds.items[2 * i + 1]) }
        }
        panic("lower: internal error (builtin)")
    else:
        panic("lower: internal error (builtin)")
    }
}

// The callee token of call nd (the `panic` identifier).
cn_tok :: fn(l: *Lowerer, nd: ast.Node) -> u32 { return first_tok(l, nd.a) }

set_fmt :: fn(l: *Lowerer, s: u32, msg: string) {
    st := &l.m.sites.items[cast(int, s)]
    st.fmt = ir.data_string(l.m, msg)
    st.fmt_len = cast(u32, len(msg))
    st.has_fmt = true
}

// The old(e) values of an ensures clause, computed at entry.
collect_olds :: fn(l: *Lowerer, n: u32) {
    if n == 0 { return }
    nd := node(l, n)
    if nd.kind == .call {
        cs := l.a_sym[nd.a]
        if cs != 0 && l.c.syms.items[cs].kind == .builtin && cast(check.B, l.c.syms.items[cs].aux) == .old {
            a0 := list_at(l, nd.b, 0)
            r := expr(l, a0)
            if is_temp(l, r) == false {
                d := new_reg(l, reg_ty(l, r))
                mov(l, d, r)
                r = d
            }
            vec.push(&l.olds, l.a, n)
            vec.push(&l.olds, l.a, r)
            return
        }
        collect_olds(l, nd.a)
        for x in list_items(l, nd.b) { collect_olds(l, x) }
        return
    }
    switch nd.kind {
    case .paren, .unary, .select, .deref, .field_init, .spread: collect_olds(l, nd.a)
    case .binary, .index:
        collect_olds(l, nd.a)
        collect_olds(l, nd.b)
    case .slice_expr:
        collect_olds(l, nd.a)
        collect_olds(l, nd.b)
        collect_olds(l, nd.c)
    case .composite:
        for x in list_items(l, nd.b) { collect_olds(l, x) }
    else:
    }
}
