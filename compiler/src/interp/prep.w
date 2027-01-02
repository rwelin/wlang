// interp/prep.w: prepared code (ir.md §7.2).
//
// Each IR function is translated on its first call: registers become
// frame byte offsets, operand types become value kinds (`VK_*`), constants
// are decoded and relocated (aggregate constants into `pool`), block
// numbers become instruction indices, and operand lists go to `xl`.

// Prepared operations: the IR ops in IR order, then specialised forms.
pub XOp :: enum u16 {
    nop
    const_; blob; str_; zero; func; mov
    add; sub; mul; div; rem; neg; abs; addw; subw; mulw
    and_; or_; xor; not; shl; shr; lnot; min; max; addc; subc; mulc
    eq; ne; lt; le; gt; ge
    cast_; trunc; bitcast_
    extract; insert; extracti; inserti
    chkgen; load; store; refoff; refidx; subslice; frameref; mkany
    chkbounds; chkslice; chkstrb; chk; chktid; trap
    call; calli; callf; intrin; dstore
    frame_enter; frame_exit; jmp; br; switch_; ret; unreachable
    trace_ret_if; trace_ret; trace_exit_if; trace_exit; trace_enter; trace_release; trace_release_ok
    // specialised
    mov8; add64; sub64; addw64; subw64; lt64; le64; gt64; ge64; eq64; ne64; ltu64; brlt64
    load8; store8; copyblob; zero_n
}

// A prepared instruction: a..f are frame offsets, constants, instruction
// indices or list indices depending on the op; e is the trap site, t a
// W type for messages.
pub XIns :: struct {
    op: XOp
    v:  u16
    a:  u32
    b:  u32
    c:  u32
    d:  u32
    e:  u32
    f:  u32
    t:  u32
}

NOREG : u32 : 0xFFFF_FFFF
XSIZE : int : 32

// Value kinds.
VK_I8  : u16 : 0
VK_I16 : u16 : 1
VK_I32 : u16 : 2
VK_I64 : u16 : 3
VK_U8  : u16 : 4
VK_U16 : u16 : 5
VK_U32 : u16 : 6
VK_U64 : u16 : 7
VK_F32 : u16 : 8
VK_F64 : u16 : 9
VK_AGG : u16 : 10
VK_STR : u16 : 11
VK_ANY : u16 : 12
VK_REF : u16 : 13

// The value kind of type t.
vk :: fn(it: *Interp, t: u32) -> u16 {
    tt := it.tt
    switch ir.class(tt, t) {
    case .int_:
        bits := ir.int_bits(tt, t)
        k: u16 = 0
        if bits == 16 { k = 1 } else if bits == 32 { k = 2 } else if bits == 64 { k = 3 }
        if !ir.int_signed(tt, t) { k += 4 }
        return k
    case .float_:
        if types.kind(tt, types.base(tt, t)) == .f32 { return VK_F32 }
        return VK_F64
    else:
        switch types.kind(tt, types.base(tt, t)) {
        case .string: return VK_STR
        case .any: return VK_ANY
        case .ptr: return VK_REF
        else: return VK_AGG
        }
    }
}

// The register slot size of type t.
slot :: fn(it: *Interp, t: u32) -> u32 {
    if ir.class(it.tt, t) != .agg { return 8 }
    s := ir.size(it.tt, t)
    return cast(u32, (s + 7) / 8 * 8)
}

// Bytes of a value of type t in memory.
msize :: fn(it: *Interp, t: u32) -> u32 { return cast(u32, ir.size(it.tt, t)) }

// v sign- or zero-extended from the width of kind k.
pub ext :: fn(v: u64, k: u16) -> u64 {
    switch k {
    case VK_I8: return bitcast(u64, cast(i64, truncate(i8, v)))
    case VK_I16: return bitcast(u64, cast(i64, truncate(i16, v)))
    case VK_I32: return bitcast(u64, cast(i64, truncate(i32, v)))
    case VK_U8: return v & 0xFF
    case VK_U16: return v & 0xFFFF
    case VK_U32: return v & 0xFFFF_FFFF
    else: return v
    }
}

// Bytes of an integer kind.
ksize :: fn(k: u16) -> u32 {
    switch k {
    case VK_I8, VK_U8: return 1
    case VK_I16, VK_U16: return 2
    case VK_I32, VK_U32, VK_F32: return 4
    else: return 8
    }
}

// Prepares IR function f (lowering it first if needed); false if it
// cannot be lowered.
pub prepare :: fn(it: *Interp, f: u32) -> bool {
    while it.pfn.n <= cast(int, f) { vec.push(&it.pfn, it.a, PFn.{ entry = -1 }) }
    if it.pfn.items[cast(int, f)].entry >= 0 { return true }
    m := it.m
    if f == 0 || cast(int, f) >= m.funcs.n { return false }
    if m.funcs.items[cast(int, f)].flags & ir.IRF_LOWERED == 0 {
        if !it.lower_fn(it.lower_ctx, f) { return false }
        if m.funcs.items[cast(int, f)].flags & ir.IRF_LOWERED == 0 { return false }
    }
    fu := m.funcs.items[cast(int, f)]
    sync_data(it)
    // register offsets
    it.roff.n = 0
    vec.push(&it.roff, it.a, 0)
    off: u32 = 0
    for r in 0..fu.nregs {
        vec.push(&it.roff, it.a, off)
        off += slot(it, m.regs.items[fu.reg0 + r])
    }
    // parameters
    pl := it.xl.n
    vec.push(&it.xl, it.a, cast(u32, fu.nparams))
    for i in 0..fu.nparams {
        vec.push(&it.xl, it.a, it.roff.items[i + 1])
        vec.push(&it.xl, it.a, slot(it, m.regs.items[fu.reg0 + i]))
    }
    // block entry indices
    entry := it.code.n
    starts := vec.make(u32, it.a, fu.nblocks + 1)
    defer vec.free_slice(it.a, starts)
    pc := entry
    for k in 0..fu.nblocks {
        starts[k] = cast(u32, pc)
        bl := m.blocks.items[fu.block0 + k]
        if bl.n < 0 { continue }
        for i in bl.first..bl.first + bl.n {
            if m.ins.items[i].op != .nop { pc += 1 }
        }
    }
    it.pfn.items[cast(int, f)] = PFn.{ entry = entry, size = cast(int, (off + 15) / 16 * 16), params = pl }
    tests := it.code.n      // the tested trace operations: their `br`s
    nt := 0
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        if bl.n < 0 { continue }
        for i in bl.first..bl.first + bl.n {
            x := m.ins.items[i]
            if x.op == .nop { continue }
            if x.op == .trace_ret_if || x.op == .trace_exit_if || x.op == .trace_release_ok { nt += 1 }
            vec.push(&it.code, it.a, prep_ins(it, f, x, starts))
        }
    }
    // the error trace (ir.md §7.2): a tested trace operation is a `br` on
    // its register to out-of-line code at the end, `.trace` and a jump back
    if nt > 0 {
        end := it.code.n
        for q in tests..end {
            o := it.code.items[q]
            if o.op != .trace_ret_if && o.op != .trace_exit_if && o.op != .trace_release_ok { continue }
            t := o
            t.op = .trace_ret
            if o.op == .trace_exit_if { t.v = TS_EXIT } else if o.op == .trace_release_ok { t.v = TS_RELEASE }
            at := cast(u32, it.code.n)
            vec.push(&it.code, it.a, t)
            vec.push(&it.code, it.a, XIns.{ op = .jmp, a = cast(u32, q + 1) })
            b := XIns.{ op = .br, a = o.a, b = at, c = cast(u32, q + 1), d = 0xFFFF_FFFF }
            if o.op == .trace_release_ok {
                b.b = cast(u32, q + 1)
                b.c = at
            }
            it.code.items[q] = b
        }
    }
    return true
}

R :: fn(it: *Interp, r: u32) -> u32 {
    if r == 0 { return NOREG }
    return it.roff.items[cast(int, r)]
}

rty :: fn(it: *Interp, f: u32, r: u32) -> u32 { return ir.reg_type(it.m, f, r) }

// A register list as [n, offset…].
reg_list :: fn(it: *Interp, l: u32) -> u32 {
    at := cast(u32, it.xl.n)
    n := 0
    if l != 0 { n = ir.list_len(it.m, l) }
    vec.push(&it.xl, it.a, cast(u32, n))
    for i in 0..n { vec.push(&it.xl, it.a, R(it, ir.list_at(it.m, l, i))) }
    return at
}

// A register list as [n, (offset, slot size)…].
sized_list :: fn(it: *Interp, f: u32, l: u32) -> u32 {
    at := cast(u32, it.xl.n)
    n := 0
    if l != 0 { n = ir.list_len(it.m, l) }
    vec.push(&it.xl, it.a, cast(u32, n))
    for i in 0..n {
        r := ir.list_at(it.m, l, i)
        vec.push(&it.xl, it.a, R(it, r))
        vec.push(&it.xl, it.a, slot(it, rty(it, f, r)))
    }
    return at
}

// A register list as [n, (offset, W type)…] (trap message arguments).
typed_list :: fn(it: *Interp, f: u32, l: u32) -> u32 {
    at := cast(u32, it.xl.n)
    n := 0
    if l != 0 { n = ir.list_len(it.m, l) }
    vec.push(&it.xl, it.a, cast(u32, n))
    for i in 0..n {
        r := ir.list_at(it.m, l, i)
        vec.push(&it.xl, it.a, R(it, r))
        vec.push(&it.xl, it.a, rty(it, f, r))
    }
    return at
}

// Appends n zero bytes to the pool; returns their offset.
pool_space :: fn(it: *Interp, n: int) -> u32 {
    at := it.pool.n
    while it.pool.n % 8 != 0 { vec.push(&it.pool, it.a, 0) }
    at = it.pool.n
    for i in 0..n { vec.push(&it.pool, it.a, 0) }
    return cast(u32, at)
}

// The bytes of blob k, relocated, at a new pool offset.
blob_bytes :: fn(it: *Interp, k: u32) -> u32 {
    m := it.m
    bl := m.blobs.items[cast(int, k)]
    at := pool_space(it, bl.size)
    p := it.pool.items[cast(int, at)..cast(int, at) + bl.size]
    for i in 0..bl.size { p[i] = m.bbytes.items[bl.off + i] }
    for j in 0..bl.nrelocs {
        r := m.relocs.items[bl.reloc0 + j]
        switch r.kind {
        case ir.RELOC_STR:
            str_ref(r.target, cast(u32, r.len), p[r.at..r.at + 24])
        case ir.RELOC_FN:
            put_le(p, r.at, SEG_CODE << 32 | cast(u64, r.target), 8)
        case ir.RELOC_POISON_PTR:
            put_le(p, r.at, SEG_STATIC << 32 | POISON_DATA, 8)
            put_le(p, r.at + 8, cast(u64, GEN_RETIRED), 4)
            put_le(p, r.at + 12, POISON_DATA - POISON_HDR, 4)
        else:
            put_le(p, r.at, SEG_CODE << 32, 8)
        }
    }
    return at
}

// spec §10.5: a call's detail slot.  d = the detail register and f = its
// size when the caller receives the detail; f = DFWD when the callee gets
// this invocation's slot; f = 0 otherwise.
DFWD : u32 : 0xFFFF_FFFF

detail_slot :: fn(it: *Interp, f: u32, x: ir.Ins, o: *XIns) {
    if x.flags & ir.IRI_DETAIL != 0 {
        r := ir.list_at(it.m, x.dst, ir.list_len(it.m, x.dst) - 1)
        o.d = R(it, r)
        o.f = msize(it, rty(it, f, r))
    } else if x.flags & ir.IRI_DFWD != 0 {
        o.f = DFWD
    }
}

// The largest value a `br` operand of type t can hold (exec's audit):
// 1 for `bool`, 2^32 - 1 for `Error`.  `br` tests all 64 bits of its slot,
// which every scalar writer keeps normalised (ir.md §7.2).
br_limit :: fn(it: *Interp, t: u32) -> u32 {
    if types.base(it.tt, t) == types.T_BOOL { return 1 }
    return 0xFFFF_FFFF
}

prep_ins :: fn(it: *Interp, f: u32, x: ir.Ins, starts: []u32) -> XIns {
    m := it.m
    tt := it.tt
    op := cast(XOp, cast(u16, cast(u8, x.op)))
    o := XIns.{ op = op, e = x.site, t = x.ty }
    switch x.op {
    case .const_:
        t := rty(it, f, x.dst)
        bits := m.consts.items[cast(int, x.a)]
        if ir.class(tt, t) == .int_ { bits = ext(bits, vk(it, t)) }
        o.a = R(it, x.dst)
        o.b = truncate(u32, bits)
        o.c = truncate(u32, bits >> 32)
    case .blob:
        t := rty(it, f, x.dst)
        at := blob_bytes(it, x.a)
        if ir.class(tt, t) != .agg {
            n := cast(int, ir.size(tt, t))
            bits := get_le(it.pool.items[cast(int, at)..cast(int, at) + n], 0, n)
            if ir.class(tt, t) == .int_ { bits = ext(bits, vk(it, t)) }
            o.op = .const_
            o.a = R(it, x.dst)
            o.b = truncate(u32, bits)
            o.c = truncate(u32, bits >> 32)
        } else {
            o.op = .copyblob
            o.a = R(it, x.dst)
            o.b = at
            o.c = msize(it, t)
        }
    case .str_:
        at := pool_space(it, 24)
        str_ref(x.a, x.b, it.pool.items[cast(int, at)..cast(int, at) + 24])
        o.op = .copyblob
        o.a = R(it, x.dst)
        o.b = at
        o.c = 24
    case .zero:
        t := rty(it, f, x.dst)
        o.a = R(it, x.dst)
        if ir.class(tt, t) == .agg && ir.needs_fill(tt, t) {
            // the zero value (type.zero.bits): zero bytes with all-ones words
            n := cast(int, msize(it, t))
            at := pool_space(it, n)
            ones: vec.Vec(i64)
            defer vec.free(&ones, it.a)
            ir.zero_ones(tt, t, 0, &ones, it.a)
            for w in vec.view(&ones) { put_le(it.pool.items[cast(int, at)..cast(int, at) + n], cast(int, w), 0xFFFF_FFFF_FFFF_FFFF, 8) }
            o.op = .copyblob
            o.b = at
            o.c = cast(u32, n)
        } else {
            o.op = .zero_n
            o.c = slot(it, t)
        }
    case .func:
        o.op = .const_
        o.a = R(it, x.dst)
        o.b = x.a
        o.c = truncate(u32, SEG_CODE)
    case .mov:
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        n := slot(it, rty(it, f, x.dst))
        s := slot(it, rty(it, f, x.a))
        if s < n { n = s }
        o.c = n
        if n == 8 { o.op = .mov8 }
    case .add, .sub, .mul, .div, .rem, .addw, .subw, .mulw, .and_, .or_, .xor, .min, .max,
         .eq, .ne, .lt, .le, .gt, .ge:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        if o.v == VK_I64 {
            switch x.op {
            case .add: o.op = .add64
            case .sub: o.op = .sub64
            case .addw: o.op = .addw64
            case .subw: o.op = .subw64
            case .lt: o.op = .lt64
            case .le: o.op = .le64
            case .gt: o.op = .gt64
            case .ge: o.op = .ge64
            case .eq: o.op = .eq64
            case .ne: o.op = .ne64
            else:
            }
        } else if o.v == VK_U64 || o.v == VK_U32 || o.v == VK_U8 || o.v == VK_U16 || o.v == VK_I32 ||
                  o.v == VK_I16 || o.v == VK_I8 {
            if x.op == .eq { o.op = .eq64 } else if x.op == .ne { o.op = .ne64 }
            if o.v != VK_I32 && o.v != VK_I16 && o.v != VK_I8 && x.op == .lt { o.op = .ltu64 }
            if (o.v == VK_I32 || o.v == VK_I16 || o.v == VK_I8) {
                switch x.op {
                case .lt: o.op = .lt64
                case .le: o.op = .le64
                case .gt: o.op = .gt64
                case .ge: o.op = .ge64
                else:
                }
            }
        }
    case .shl, .shr:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        o.d = cast(u32, vk(it, rty(it, f, x.b)))
    case .neg, .abs, .not, .lnot:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
    case .addc, .subc, .mulc:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        o.d = R(it, x.c)
    case .cast_:
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.t = x.ty
        o.d = rty(it, f, x.a)
        o.c = slot(it, x.ty)
    case .trunc:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
    case .bitcast_:
        o.v = vk(it, rty(it, f, x.dst))
        o.d = cast(u32, vk(it, rty(it, f, x.a)))
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
    case .extract:
        t := rty(it, f, x.dst)
        o.v = vk(it, t)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = x.b
        o.d = msize(it, t)
    case .insert:
        t := rty(it, f, x.a)
        o.v = vk(it, t)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = x.b
        o.d = msize(it, t)
    case .extracti:
        o.v = vk(it, x.ty)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        o.d = msize(it, x.ty)
    case .inserti:
        t := rty(it, f, x.a)
        o.v = vk(it, t)
        o.a = R(it, x.dst)
        o.b = R(it, x.b)
        o.c = R(it, x.a)
        o.d = msize(it, t)
    case .chkgen, .chk:
        o.a = R(it, x.a)
    case .load:
        t := rty(it, f, x.dst)
        o.v = vk(it, t)
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = x.b
        o.d = msize(it, t)
        if o.v == VK_I64 || o.v == VK_U64 { o.op = .load8 }
    case .store:
        o.v = vk(it, x.ty)
        o.a = R(it, x.a)
        o.b = x.b
        o.c = R(it, x.c)
        o.d = msize(it, x.ty)
        if x.c != 0 && (o.v == VK_I64 || o.v == VK_U64) { o.op = .store8 }
    case .refoff:
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = x.b
    case .refidx:
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        o.d = msize(it, types.get(tt, types.base(tt, rty(it, f, x.dst))).elem)
    case .subslice:
        st := types.base(tt, rty(it, f, x.a))
        et: u32 = types.T_U8
        k := types.kind(tt, st)
        if k == .slice {
            et = types.get(tt, st).elem
        } else if k == .ptr {
            at := types.base(tt, types.get(tt, st).elem)
            et = types.get(tt, at).elem
        }
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = R(it, x.b)
        o.d = R(it, x.c)
        o.f = msize(it, et)
    case .frameref:
        o.a = R(it, x.dst)
        o.b = x.a
    case .mkany:
        o.a = R(it, x.dst)
        o.b = R(it, x.a)
        o.c = x.b
    case .chkbounds, .chkstrb:
        o.a = R(it, x.a)
        o.b = R(it, x.b)
        o.d = cast(u32, vk(it, rty(it, f, x.a)))
    case .chkslice:
        o.a = R(it, x.a)
        o.b = R(it, x.b)
        o.c = R(it, x.c)
    case .chktid:
        o.a = R(it, x.a)
        o.b = x.b
    case .trap:
        o.a = typed_list(it, f, x.a)
    case .call:
        o.a = x.a
        o.b = reg_list(it, x.b)
        o.c = reg_list(it, x.dst)
        detail_slot(it, f, x, &o)
    case .calli:
        o.a = R(it, x.a)
        o.b = reg_list(it, x.b)
        o.c = reg_list(it, x.dst)
        detail_slot(it, f, x, &o)
    case .dstore:
        o.a = R(it, x.a)
        o.c = msize(it, x.ty)
    case .callf:
        o.a = foreign_index(it, x.a, x.c)
        o.b = typed_list(it, f, x.b)
        o.c = typed_list(it, f, x.dst)
    case .intrin:
        o.v = cast(u16, x.a)
        o.a = x.c
        o.b = typed_list(it, f, x.b)
        o.c = typed_list(it, f, x.dst)
        if x.ty != 0 { o.d = msize(it, x.ty) }
    case .frame_enter:
        o.a = x.a
    case .jmp:
        o.a = starts[cast(int, x.a)]
    case .br:
        o.a = R(it, x.a)
        o.b = starts[cast(int, x.b)]
        o.c = starts[cast(int, x.c)]
        o.d = br_limit(it, rty(it, f, x.a))
    case .switch_:
        o.a = R(it, x.a)
        o.v = vk(it, rty(it, f, x.a))
        at := cast(u32, it.xl.n)
        n := ir.list_len(m, x.b) / 2
        vec.push(&it.xl, it.a, cast(u32, n))
        for i in 0..n {
            bits := ext(m.consts.items[cast(int, ir.list_at(m, x.b, 2 * i))], o.v)
            vec.push(&it.xl, it.a, truncate(u32, bits))
            vec.push(&it.xl, it.a, truncate(u32, bits >> 32))
            vec.push(&it.xl, it.a, starts[cast(int, ir.list_at(m, x.b, 2 * i + 1))])
        }
        o.b = at
        o.c = starts[cast(int, x.c)]
    case .ret:
        o.a = sized_list(it, f, x.a)
    case .trace_ret_if, .trace_ret, .trace_exit_if, .trace_exit, .trace_release_ok:
        // trace_ret: v = TS_RET, a = the error, b = the packed operand, c = the site
        o.a = R(it, x.a)
        o.b = x.b
        o.c = x.site
        if x.op == .trace_exit || x.op == .trace_exit_if { o.v = TS_EXIT }
        if x.op == .trace_release_ok { o.v = TS_RELEASE }
        if x.op == .trace_exit { o.op = .trace_ret }
    case .trace_enter, .trace_release:
        o.op = .trace_ret
        o.v = TS_ENTER
        if x.op == .trace_release { o.v = TS_RELEASE }
    else:
    }
    return o
}
