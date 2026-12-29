// cgen/cfunc.w: the translation of one IR function into a C function
// (design.md §13.1 "Functions", "Checks").
//
// Registers are C locals rN (parameters r1..rN), blocks labels bN emitted
// only when a goto needs them.  Block-0 constants that are defined once
// are substituted into their uses (literals, the string and blob globals
// w_sK / w_gK, function names).  Pure instructions whose result no emitted
// instruction reads are dropped.  A generation check is dropped when an
// earlier check of the same header (the same register version, or one it
// was derived from by refoff/refidx/subslice/mov) in the same block
// dominates it with no call or raw memory write in between (spec
// opt.check.dominated).  Every check precedes the C operation it guards
// (ctarget.no_c_ub).

// ---- prototypes ------------------------------------------------------------------------------

// The result type i of IR function f.
res_type :: fn(g: *Gen, f: u32, i: int) -> u32 {
    fu := g.m.funcs.items[cast(int, f)]
    return types.result(g.tt, fu.ty, i)
}

// Writes the C declarator of IR function f (without ';' or body).
proto :: fn(g: *Gen, f: u32) {
    fu := g.m.funcs.items[cast(int, f)]
    if !g.o.lib { s(g, "static ") }
    if fu.nres == 0 { s(g, "void") } else { s(g, ctype(g, res_type(g, f, 0))) }
    s(g, " ")
    s(g, g.fname.items[cast(int, f)])
    s(g, "(")
    n := 0
    for r in 1..fu.nparams + 1 {
        if n > 0 { s(g, ", ") }
        s(g, ctype(g, ir.reg_type(g.m, f, cast(u32, r))))
        s(g, " r")
        u(g, cast(u64, r))
        n += 1
    }
    for i in 1..fu.nres {
        if n > 0 { s(g, ", ") }
        s(g, ctype(g, res_type(g, f, i)))
        s(g, " *w_o")
        u(g, cast(u64, i + 1))
        n += 1
    }
    d := slot_type(g, fu.ty)
    if d != 0 {
        if n > 0 { s(g, ", ") }
        s(g, ctype(g, d))
        s(g, " *w_ds")
        n += 1
    }
    if n == 0 { s(g, "void") }
    s(g, ")")
}

// spec §10.5: functions of type ft take a trailing detail slot pointer
// (D *w_ds, 0 when the caller does not receive the detail) iff their
// detail type D has a size; returns D then, else 0.
pub slot_type :: fn(g: *Gen, ft: u32) -> u32 {
    if ft == 0 { return 0 }
    d := types.detail(g.tt, ft)
    if d == 0 || ir.size(g.tt, d) == 0 { return 0 }
    return d
}

// ---- registers and operands -----------------------------------------------------------------

rt :: fn(g: *Gen, r: u32) -> u32 { return ir.reg_type(g.m, g.f, r) }

reg :: fn(g: *Gen, r: u32) {
    s(g, "r")
    u(g, cast(u64, r))
}

// Writes the value of register r (a substituted constant or rN).
op :: fn(g: *Gen, r: u32) {
    if g.issub.items[cast(int, r)] != 0 {
        if g.sub.items[cast(int, r)] == "" { materialise(g, r) }
        s(g, g.sub.items[cast(int, r)])
        return
    }
    reg(g, r)
}

// Makes the global of a substituted string, blob or zero template (on
// its first use, so that unused ones are not emitted).
materialise :: fn(g: *Gen, r: u32) {
    m := g.m
    x := m.ins.items[cast(int, g.pend.items[cast(int, r)]) - 1]
    o := g.out
    e := ""
    switch x.op {
    case .str_: e = global_name(g, "w_s", str_global(g, x.a, x.b))
    case .blob: e = global_name(g, "w_g", blob_global(g, x.a))
    else: e = global_name(g, "w_g", zero_global(g, rt(g, x.dst)))
    }
    g.out = o
    g.sub.items[cast(int, r)] = e
}

// Can &op(r) be taken?
addressable :: fn(g: *Gen, r: u32) -> bool {
    return g.issub.items[cast(int, r)] == 0 || g.pend.items[cast(int, r)] != 0
}

// "{ T w_t = EXPR; " when op(r) is not addressable; then lvop writes the
// addressable operand and lvend closes the block.
lvbegin :: fn(g: *Gen, r: u32) -> bool {
    if addressable(g, r) { return false }
    s(g, "{ ")
    s(g, ctype(g, rt(g, r)))
    s(g, " w_t = ")
    op(g, r)
    s(g, "; ")
    return true
}

lvop :: fn(g: *Gen, r: u32, tmp: bool) {
    if tmp { s(g, "w_t") } else { op(g, r) }
}

lvend :: fn(g: *Gen, tmp: bool) {
    if tmp { s(g, " }") }
}

ind :: fn(g: *Gen) { s(g, "    ") }

ibits :: fn(g: *Gen, t: u32) -> int { return ir.int_bits(g.tt, t) }

isgn :: fn(g: *Gen, t: u32) -> bool { return ir.int_signed(g.tt, t) }

is_float_t :: fn(g: *Gen, t: u32) -> bool { return ir.class(g.tt, t) == .float_ }

is_f32 :: fn(g: *Gen, t: u32) -> bool { return types.kind(g.tt, types.base(g.tt, t)) == .f32 }

// Register r as a w_u64 (zero- or sign-extended per its type).
op_u64 :: fn(g: *Gen, r: u32) {
    t := rt(g, r)
    if ibits(g, t) == 64 {
        if isgn(g, t) {
            s(g, "W_S2U(")
            op(g, r)
            s(g, ")")
        } else {
            op(g, r)
        }
        return
    }
    if isgn(g, t) { s(g, "W_S2U(W_IS(") } else { s(g, "(W_IU(") }
    op(g, r)
    s(g, "))")
}

// Register r as a w_i64.
op_i64 :: fn(g: *Gen, r: u32) {
    t := rt(g, r)
    if ibits(g, t) == 64 {
        if isgn(g, t) {
            op(g, r)
        } else {
            s(g, "W_U2S(")
            op(g, r)
            s(g, ")")
        }
        return
    }
    if isgn(g, t) { s(g, "W_IS(") } else { s(g, "W_U2S(W_IU(") }
    op(g, r)
    if isgn(g, t) { s(g, ")") } else { s(g, "))") }
}

// Register r (a checked non-negative index) as a size_t.
op_idx :: fn(g: *Gen, r: u32) {
    if ibits(g, rt(g, r)) == 64 {
        s(g, "W_IDX(")
        op(g, r)
        s(g, ")")
        return
    }
    s(g, "(size_t)")
    op(g, r)
}

// The canonical name of type t, as text arguments "OFF, LEN".
type_text :: fn(g: *Gen, t: u32) {
    nm := types.name(g.tt, t, g.a)
    text_args(g, nm)
    str.free(g.a, nm)
}

// The bits of an integer constant of type t, zero- or sign-extended.
norm :: fn(g: *Gen, t: u32, bits: u64) -> u64 {
    n := ibits(g, t)
    if n >= 64 { return bits }
    mask := (cast(u64, 1) << cast(u64, n)) - 1
    v := bits & mask
    if isgn(g, t) && v >> cast(u64, n - 1) != 0 { v |= ~mask }
    return v
}

is_const :: fn(g: *Gen, r: u32) -> bool { return g.cst.items[cast(int, r)] != 0 }

is_zero :: fn(g: *Gen, r: u32) -> bool { return is_const(g, r) && g.cbits.items[cast(int, r)] == 0 }

// Writes the unsigned 64-bit comparison a OP b (">", ">=", "<"), folding
// the forms gcc's -Wtype-limits rejects (an unsigned value against 0).
ucmp :: fn(g: *Gen, a: u32, cmp: string, b: u32) {
    if cmp == ">" && is_zero(g, a) || cmp == "<" && is_zero(g, b) {
        s(g, "0")
        return
    }
    if cmp == ">=" && is_zero(g, b) {
        s(g, "1")
        return
    }
    if is_const(g, a) && is_const(g, b) {
        x := g.cbits.items[cast(int, a)]
        y := g.cbits.items[cast(int, b)]
        r := false
        if cmp == ">" { r = x > y } else if cmp == ">=" { r = x >= y } else { r = x < y }
        if r { s(g, "1") } else { s(g, "0") }
        return
    }
    if cmp == ">" { s(g, "W_GT_U(") } else if cmp == ">=" { s(g, "W_GE_U(") } else { s(g, "W_LT_U(") }
    op_u64(g, a)
    s(g, ", ")
    op_u64(g, b)
    s(g, ")")
}

// ---- literals --------------------------------------------------------------------------------

// Writes the C literal of constant bits (target representation) of type t.
lit :: fn(g: *Gen, t: u32, bits: u64) {
    tt := g.tt
    bt := types.base(tt, t)
    k := types.kind(tt, bt)
    switch k {
    case .f64:
        float_lit(g, bitcast(f64, bits), false)
        return
    case .f32:
        x := cast(f64, bitcast(f32, truncate(u32, bits)))
        float_lit(g, x, true)
        return
    case .rawptr:
        if bits == 0 { s(g, "((w_rawptr)0)") } else {
            s(g, "W_U2P(W_KU(")
            bhex(g.out, g.a, truncate(u32, bits >> 32))
            s(g, ", ")
            bhex(g.out, g.a, truncate(u32, bits))
            s(g, "))")
        }
        return
    case .func:
        s(g, "((w_fnptr)0)")
        return
    case .boolean:
        if bits & 0xFF != 0 { s(g, "1") } else { s(g, "0") }
        return
    else:
    }
    n := ibits(g, t)
    sg := isgn(g, t)
    v := bits
    if n < 64 {
        mask := (cast(u64, 1) << cast(u64, n)) - 1
        v = bits & mask
        if sg && v >> cast(u64, n - 1) != 0 { v |= ~mask }
    }
    if n == 64 {
        sv := bitcast(i64, v)
        if sg && sv >= -2147483648 && sv < 2147483648 {
            s(g, "W_IS(")
            int_lit32(g, sv)
            s(g, ")")
        } else if !sg && v < 2147483648 {
            s(g, "W_IU(")
            u(g, v)
            s(g, "U)")
        } else {
            if sg { s(g, "W_KS(") } else { s(g, "W_KU(") }
            bhex(g.out, g.a, truncate(u32, v >> 32))
            s(g, ", ")
            bhex(g.out, g.a, truncate(u32, v))
            s(g, ")")
        }
        return
    }
    if sg {
        int_lit32(g, bitcast(i64, v))
    } else {
        u(g, v)
        if n == 32 { s(g, "U") }
    }
}

int_lit32 :: fn(g: *Gen, v: i64) {
    if v == -2147483648 {
        s(g, "(-2147483647 - 1)")
    } else if v < 0 {
        s(g, "(")
        si(g, v)
        s(g, ")")
    } else {
        si(g, v)
    }
}

float_lit :: fn(g: *Gen, x: f64, single: bool) {
    if x != x || x == 1.0 / 0.0 || x == -1.0 / 0.0 {
        if single {
            s(g, "w_f32_of(")
            bhex(g.out, g.a, bitcast(u32, cast(f32, x)))
        } else {
            b := bitcast(u64, x)
            s(g, "w_f64_of(")
            bhex(g.out, g.a, truncate(u32, b >> 32))
            s(g, ", ")
            bhex(g.out, g.a, truncate(u32, b))
        }
        s(g, ")")
        return
    }
    buf: [40]u8
    n := flt.format(x, 64, buf[..])
    if single { s(g, "((float)") } else { s(g, "(") }
    bput(g.out, g.a, buf[..n])
    s(g, ")")
}

// A C literal of value v (as i64 bits) in the C type of t, written into a
// fresh string.
lit_string :: fn(g: *Gen, t: u32, bits: u64) -> string {
    b: Buf
    o := g.out
    g.out = &b
    lit(g, t, bits)
    g.out = o
    r := to_string(g.fa, vec.view(&b))
    vec.free(&b, g.a)
    return r
}

// ---- the function ----------------------------------------------------------------------------

translate :: fn(g: *Gen, f: u32) {
    m := g.m
    a := g.a
    fu := m.funcs.items[cast(int, f)]
    g.f = f
    g.fu = fu
    ar := mem.arena(a, 65536)
    fa := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    g.fa = &fa
    nr := fu.nregs + 1
    vec.clear(&g.sub)
    vec.clear(&g.issub)
    vec.clear(&g.pend)
    vec.clear(&g.cst)
    vec.clear(&g.cbits)
    vec.clear(&g.ndef)
    vec.clear(&g.need)
    vec.clear(&g.ver)
    vec.clear(&g.rootr)
    vec.clear(&g.rootv)
    vec.clear(&g.chkv)
    vec.clear(&g.chke)
    for i in 0..nr {
        vec.push(&g.sub, a, "")
        vec.push(&g.issub, a, 0)
        vec.push(&g.pend, a, 0)
        vec.push(&g.cst, a, 0)
        vec.push(&g.cbits, a, 0)
        vec.push(&g.ndef, a, 0)
        vec.push(&g.need, a, 0)
        vec.push(&g.ver, a, 0)
        vec.push(&g.rootr, a, 0)
        vec.push(&g.rootv, a, 0)
        vec.push(&g.chkv, a, 0)
        vec.push(&g.chke, a, 0)
    }
    vec.clear(&g.lbl)
    for k in 0..fu.nblocks + 1 { vec.push(&g.lbl, a, 0) }
    // definitions
    calls := false
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            x := m.ins.items[j]
            each_def(g, x, true)
            if x.op == .call || x.op == .calli || x.op == .callf { calls = true }
        }
    }
    // block-0 constants defined once
    b0 := m.blocks.items[fu.block0]
    for j in b0.first..b0.first + b0.n {
        x := m.ins.items[j]
        if x.op != .const_ && x.op != .str_ && x.op != .blob && x.op != .func && x.op != .zero { continue }
        if x.dst == 0 || cast(int, x.dst) <= fu.nparams || g.ndef.items[cast(int, x.dst)] != 1 { continue }
        e := ""
        t := rt(g, x.dst)
        switch x.op {
        case .const_:
            e = lit_string(g, t, m.consts.items[cast(int, x.a)])
            if ir.class(g.tt, t) == .int_ {
                g.cst.items[cast(int, x.dst)] = 1
                g.cbits.items[cast(int, x.dst)] = norm(g, t, m.consts.items[cast(int, x.a)])
            }
        case .str_, .blob:
            g.pend.items[cast(int, x.dst)] = cast(u32, j + 1)
            g.issub.items[cast(int, x.dst)] = 1
        case .func:
            b: Buf
            o := g.out
            g.out = &b
            s(g, "((w_fnptr)")
            fn_value(g, x.a)
            s(g, ")")
            g.out = o
            e = to_string(g.fa, vec.view(&b))
            vec.free(&b, a)
        case .zero:
            c := ir.class(g.tt, t)
            if c != .agg {
                e = lit_string(g, t, 0)
                if c == .int_ { g.cst.items[cast(int, x.dst)] = 1 }
            } else if ir.size(g.tt, t) > 0 {
                g.pend.items[cast(int, x.dst)] = cast(u32, j + 1)
                g.issub.items[cast(int, x.dst)] = 1
            }
        else:
        }
        if e != "" {
            g.sub.items[cast(int, x.dst)] = e
            g.issub.items[cast(int, x.dst)] = 1
        }
    }
    // registers read by emitted code (pure instructions with unread results are dropped)
    changed := true
    while changed {
        changed = false
        k := fu.nblocks - 1
        while k >= 0 {
            bl := m.blocks.items[fu.block0 + k]
            j := bl.first + bl.n - 1
            while j >= bl.first {
                x := m.ins.items[j]
                if live(g, x) && mark_uses(g, x) { changed = true }
                j -= 1
            }
            k -= 1
        }
    }
    g.usesw = g.o.tests && fu.flags & ir.IRF_STD == 0 && calls
    // labels: every jump target that is not the next block
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        if bl.n == 0 { continue }
        x := m.ins.items[bl.first + bl.n - 1]
        switch x.op {
        case .jmp:
            if cast(int, x.a) != k + 1 { g.lbl.items[cast(int, x.a)] = 1 }
        case .br:
            if cast(int, x.b) != k + 1 { g.lbl.items[cast(int, x.b)] = 1 }
            if cast(int, x.c) != k + 1 { g.lbl.items[cast(int, x.c)] = 1 }
        case .switch_:
            g.lbl.items[cast(int, x.c)] = 1
            n := ir.list_len(m, x.b) / 2
            for i in 0..n { g.lbl.items[cast(int, ir.list_at(m, x.b, 2 * i + 1))] = 1 }
        else:
        }
    }
    // the body
    fb: Buf
    defer vec.free(&fb, a)
    g.out = &fb
    probes := false
    for k in 0..fu.nblocks {
        if g.lbl.items[k] != 0 {
            s(g, "b")
            u(g, cast(u64, k))
            s(g, ":;\n")
        }
        g.epoch += 1
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            if ins(g, m.ins.items[j], k) { probes = true }
        }
    }
    // the function
    g.out = &g.body
    s(g, "\n")
    proto(g, f)
    s(g, " {\n")
    for r in fu.nparams + 1..nr {
        if g.issub.items[r] != 0 { continue }
        if g.ndef.items[r] == 0 && g.need.items[r] == 0 { continue }
        ind(g)
        s(g, ctype(g, rt(g, cast(u32, r))))
        s(g, " r")
        u(g, cast(u64, r))
        s(g, ";\n")
    }
    if fu.flags & ir.IRF_FRAME != 0 { s(g, "    w_rawptr w_fb;\n    w_u32 w_fg, w_fh;\n") }
    if probes { s(g, "    W_SPDECL\n") }
    if g.fcs.items[cast(int, f)] != 0 { s(g, "    w_u32 w_csv = w_cs;\n") }
    if g.usesw { s(g, "    w_u32 w_us0 = w_us;\n") }
    for r in 1..fu.nparams + 1 {
        s(g, "    (void)r")
        u(g, cast(u64, r))
        s(g, ";\n")
    }
    if slot_type(g, fu.ty) != 0 { s(g, "    (void)w_ds;\n") }
    bput(&g.body, a, vec.view(&fb))
    s(g, "}\n")
}

global_name :: fn(g: *Gen, prefix: string, k: int) -> string {
    b: Buf
    bs(&b, g.a, prefix)
    bu(&b, g.a, cast(u64, k))
    r := to_string(g.fa, vec.view(&b))
    vec.free(&b, g.a)
    return r
}

// Counts the definitions of x (count) or bumps their versions.
each_def :: fn(g: *Gen, x: ir.Ins, count: bool) {
    m := g.m
    switch x.op {
    case .call, .calli, .callf, .intrin:
        for i in 0..ir.list_len(m, x.dst) { def(g, ir.list_at(m, x.dst, i), count) }
    case .addc, .subc, .mulc:
        def(g, x.dst, count)
        def(g, x.c, count)
    case .dstore:
    case .store, .chkgen, .chkbounds, .chkslice, .chkstrb, .chk, .chktid, .trap, .zone_begin, .zone_end, .count,
         .frame_enter, .frame_exit, .jmp, .br, .switch_, .ret, .unreachable, .nop:
    else:
        def(g, x.dst, count)
    }
}

def :: fn(g: *Gen, r: u32, count: bool) {
    if r == 0 { return }
    if count {
        g.ndef.items[cast(int, r)] += 1
        return
    }
    g.ver.items[cast(int, r)] += 1
    g.rootr.items[cast(int, r)] = r
    g.rootv.items[cast(int, r)] = g.ver.items[cast(int, r)]
}

// Is x emitted (it has an effect, can trap, or its result is read)?
live :: fn(g: *Gen, x: ir.Ins) -> bool {
    if x.op == .nop { return false }
    if !pure(g, x) { return true }
    if g.issub.items[cast(int, x.dst)] != 0 { return false }
    return g.need.items[cast(int, x.dst)] != 0
}

// Instructions without effects or traps whose only output is dst.
pure :: fn(g: *Gen, x: ir.Ins) -> bool {
    switch x.op {
    case .const_, .blob, .str_, .zero, .func, .mov, .addw, .subw, .mulw, .and_, .or_, .xor, .not, .lnot,
         .min, .max, .extract, .insert, .extracti, .inserti, .load, .refoff, .refidx, .subslice, .frameref,
         .mkany, .trunc, .bitcast_:
        return true
    case .eq, .ne, .lt, .le, .gt, .ge:
        return types.kind(g.tt, types.base(g.tt, x.ty)) != .string
    case .add, .sub, .mul, .div, .rem, .neg, .abs:
        return is_float_t(g, x.ty)
    case .cast_:
        return !cast_checks(g, rt(g, x.a), x.ty)
    else:
        return false
    }
}

use :: fn(g: *Gen, r: u32) -> bool {
    if r == 0 || g.need.items[cast(int, r)] != 0 { return false }
    g.need.items[cast(int, r)] = 1
    return true
}

use_list :: fn(g: *Gen, l: u32) -> bool {
    ch_ := false
    for i in 0..ir.list_len(g.m, l) {
        if use(g, ir.list_at(g.m, l, i)) { ch_ = true }
    }
    return ch_
}

// Marks the registers x reads; returns whether a mark is new.
mark_uses :: fn(g: *Gen, x: ir.Ins) -> bool {
    c := false
    switch x.op {
    case .mov, .neg, .abs, .not, .lnot, .cast_, .trunc, .bitcast_, .extract, .chkgen, .load, .refoff, .mkany, .chk,
         .chktid, .br, .switch_:
        c = use(g, x.a)
    case .add, .sub, .mul, .div, .rem, .addw, .subw, .mulw, .and_, .or_, .xor, .shl, .shr, .min, .max,
         .addc, .subc, .mulc, .eq, .ne, .lt, .le, .gt, .ge, .extracti, .refidx, .chkbounds, .chkstrb:
        if use(g, x.a) { c = true }
        if use(g, x.b) { c = true }
    case .insert:
        if use(g, x.a) { c = true }
        if use(g, x.dst) { c = true }
    case .inserti:
        if use(g, x.a) { c = true }
        if use(g, x.b) { c = true }
        if use(g, x.dst) { c = true }
    case .store:
        if use(g, x.a) { c = true }
        if use(g, x.c) { c = true }
    case .subslice, .chkslice:
        if use(g, x.a) { c = true }
        if use(g, x.b) { c = true }
        if use(g, x.c) { c = true }
    case .count:
        c = use(g, x.c)
    case .dstore:
        c = use(g, x.a)
    case .trap, .ret:
        c = use_list(g, x.a)
    case .call, .callf, .intrin:
        c = use_list(g, x.b)
    case .calli:
        if use(g, x.a) { c = true }
        if use_list(g, x.b) { c = true }
    else:
    }
    return c
}

needed :: fn(g: *Gen, r: u32) -> bool {
    return r != 0 && g.need.items[cast(int, r)] != 0
}

// ---- instructions ----------------------------------------------------------------------------

// Emits instruction x of block k; returns whether it emitted a stack probe.
ins :: fn(g: *Gen, x: ir.Ins, k: int) -> bool {
    m := g.m
    probe := false
    if !live(g, x) {
        each_def(g, x, false)
        return false
    }
    if pure(g, x) && g.issub.items[cast(int, x.dst)] != 0 {
        each_def(g, x, false)
        return false
    }
    derived := x.op == .refoff || x.op == .refidx || x.op == .subslice || x.op == .mov
    rr: u32 = 0
    rv: u32 = 0
    if derived { rr, rv = root(g, x.a) }
    switch x.op {
    case .const_:
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        lit(g, rt(g, x.dst), m.consts.items[cast(int, x.a)])
        s(g, ";\n")
    case .str_:
        kk := str_global(g, x.a, x.b)
        ind(g)
        reg(g, x.dst)
        s(g, " = w_s")
        u(g, cast(u64, kk))
        s(g, ";\n")
    case .blob:
        kk := blob_global(g, x.a)
        ind(g)
        reg(g, x.dst)
        s(g, " = w_g")
        u(g, cast(u64, kk))
        s(g, ";\n")
    case .zero:
        t := rt(g, x.dst)
        if ir.class(g.tt, t) != .agg {
            ind(g)
            reg(g, x.dst)
            s(g, " = ")
            lit(g, t, 0)
            s(g, ";\n")
        } else if ir.size(g.tt, t) > 0 {
            if needs_fill(g, t) {
                kk := zero_global(g, t)
                ind(g)
                reg(g, x.dst)
                s(g, " = w_g")
                u(g, cast(u64, kk))
                s(g, ";\n")
            } else {
                s(g, "    memset(&")
                reg(g, x.dst)
                s(g, ", 0, sizeof ")
                reg(g, x.dst)
                s(g, ");\n")
            }
        }
    case .func:
        ind(g)
        reg(g, x.dst)
        s(g, " = (w_fnptr)")
        fn_value(g, x.a)
        s(g, ";\n")
    case .mov:
        move(g, x.dst, x.a)
    case .add, .sub, .mul:
        arith(g, x)
    case .div, .rem:
        divide(g, x)
    case .neg, .abs:
        unary(g, x)
    case .addw, .subw, .mulw, .and_, .or_, .xor, .min, .max:
        wrapping(g, x)
    case .not:
        ind(g)
        reg(g, x.dst)
        if ibits(g, x.ty) == 64 {
            s(g, " = W_NOT(")
            op(g, x.a)
            s(g, ");\n")
        } else {
            s(g, " = (")
            s(g, ctype(g, x.ty))
            s(g, ")~")
            op(g, x.a)
            s(g, ";\n")
        }
    case .lnot:
        ind(g)
        reg(g, x.dst)
        s(g, " = !")
        op(g, x.a)
        s(g, ";\n")
    case .shl, .shr:
        shift(g, x)
    case .addc, .subc, .mulc:
        checked_op(g, x)
    case .eq, .ne, .lt, .le, .gt, .ge:
        compare(g, x)
    case .cast_:
        conv(g, x)
    case .trunc:
        trunc_op(g, x)
    case .bitcast_:
        tmp := lvbegin(g, x.a)
        if !tmp { ind(g) }
        s(g, "memcpy(&")
        reg(g, x.dst)
        s(g, ", &")
        lvop(g, x.a, tmp)
        s(g, ", sizeof ")
        reg(g, x.dst)
        s(g, ");")
        lvend(g, tmp)
        s(g, "\n")
    case .extract:
        extract(g, x)
    case .insert:
        insert(g, x)
    case .extracti:
        elem_op(g, x, false)
    case .inserti:
        elem_op(g, x, true)
    case .chkgen:
        chkgen(g, x)
    case .load:
        sz := ir.size(g.tt, rt(g, x.dst))
        if sz > 0 {
            s(g, "    memcpy(&")
            reg(g, x.dst)
            s(g, ", ")
            op(g, x.a)
            s(g, ".addr")
            if x.b != 0 {
                s(g, " + ")
                u(g, cast(u64, x.b))
            }
            s(g, ", ")
            si(g, sz)
            s(g, ");\n")
        }
    case .store:
        store(g, x)
    case .refoff:
        refoff(g, x)
    case .refidx:
        refidx(g, x)
    case .subslice:
        subslice(g, x)
    case .frameref:
        ind(g)
        reg(g, x.dst)
        s(g, ".addr = w_fb + ")
        u(g, cast(u64, x.a))
        s(g, "; ")
        reg(g, x.dst)
        s(g, ".gen = w_fg; ")
        reg(g, x.dst)
        s(g, ".hoff = w_fh + ")
        u(g, cast(u64, x.a))
        s(g, "U;\n")
    case .mkany:
        ind(g)
        reg(g, x.dst)
        s(g, ".addr = ")
        op(g, x.a)
        s(g, ".addr; ")
        reg(g, x.dst)
        s(g, ".gen = ")
        op(g, x.a)
        s(g, ".gen; ")
        reg(g, x.dst)
        s(g, ".hoff = ")
        op(g, x.a)
        s(g, ".hoff; ")
        reg(g, x.dst)
        s(g, ".tid = ")
        u(g, cast(u64, x.b))
        s(g, "U; ")
        reg(g, x.dst)
        s(g, ".pad = 0;\n")
    case .chkbounds:
        k2 := site(g, x.site)
        if is_const(g, x.a) && is_const(g, x.b) && g.cbits.items[cast(int, x.a)] < g.cbits.items[cast(int, x.b)] {
            return false
        }
        s(g, "    if (W_UNLIKELY(")
        ucmp(g, x.a, ">=", x.b)
        s(g, ")) w_trap_bounds(")
        u(g, cast(u64, k2))
        s(g, ", ")
        op_u64(g, x.a)
        if isgn(g, rt(g, x.a)) { s(g, ", 1, ") } else { s(g, ", 0, ") }
        op_u64(g, x.b)
        s(g, ");\n")
    case .chkslice:
        k2 := site(g, x.site)
        s(g, "    if (W_UNLIKELY(")
        ucmp(g, x.a, ">", x.b)
        s(g, " || ")
        ucmp(g, x.b, ">", x.c)
        s(g, ")) w_trap_slice(")
        u(g, cast(u64, k2))
        s(g, ", ")
        op_u64(g, x.a)
        s(g, ", ")
        op_u64(g, x.b)
        s(g, ", ")
        op_u64(g, x.c)
        s(g, ");\n")
    case .chkstrb:
        k2 := site(g, x.site)
        s(g, "    if (W_LT_U(")
        op_u64(g, x.b)
        s(g, ", ")
        op(g, x.a)
        s(g, ".len)) { W_CHKGEN(")
        u(g, cast(u64, k2))
        s(g, ", ")
        op(g, x.a)
        s(g, "); if (W_UNLIKELY((")
        op(g, x.a)
        s(g, ".addr[")
        op_idx(g, x.b)
        s(g, "] & 0xC0) == 0x80)) w_trap_strb(")
        u(g, cast(u64, k2))
        s(g, ", ")
        op_u64(g, x.b)
        s(g, "); }\n")
    case .chk:
        check_op(g, x)
    case .chktid:
        k2 := site(g, x.site)
        s(g, "    if (W_UNLIKELY(")
        op(g, x.a)
        s(g, ".tid != ")
        u(g, cast(u64, x.b))
        s(g, "U)) w_trap_any(")
        u(g, cast(u64, k2))
        s(g, ", ")
        op(g, x.a)
        s(g, ".tid, ")
        u(g, cast(u64, x.b))
        s(g, "U);\n")
    case .trap:
        trap_op(g, x)
    case .call, .calli:
        probe = call(g, x)
        g.epoch += 1
    case .callf:
        foreign_call(g, x)
        g.epoch += 1
    case .intrin:
        intrinsic(g, x)
    case .dstore:
        s(g, "    if (w_ds) *w_ds = ")
        op(g, x.a)
        s(g, ";\n")
    case .zone_begin:
        s(g, "    w_zb(")
        u(g, cast(u64, x.a))
        s(g, "U, ")
        u(g, cast(u64, x.b))
        s(g, "U);\n")
    case .zone_end:
        s(g, "    w_ze();\n")
    case .count:
        s(g, "    w_count(")
        u(g, cast(u64, x.a))
        s(g, "U, ")
        u(g, cast(u64, x.b))
        s(g, "U, ")
        if x.c == 0 { s(g, "W_IS(1)") } else { op_i64(g, x.c) }
        s(g, ");\n")
    case .frame_enter:
        s(g, "    w_fb = w_frame_enter(")
        u(g, cast(u64, x.a))
        s(g, "UL, w_csv);\n    w_fg = w_fr_g;\n    w_fh = w_fr_h;\n")
    case .frame_exit:
        s(g, "    w_frame_exit();\n")
        g.epoch += 1
    case .jmp:
        if cast(int, x.a) != k + 1 {
            s(g, "    goto b")
            u(g, cast(u64, x.a))
            s(g, ";\n")
        }
    case .br:
        branch(g, x, k)
    case .switch_:
        switch_op(g, x)
    case .ret:
        ret_op(g, x)
    case .unreachable:
        s(g, "    w_unreachable(")
        u(g, cast(u64, site(g, x.site)))
        s(g, ");\n")
    else:
    }
    each_def(g, x, false)
    // derived references share their root's header
    if derived {
        g.rootr.items[cast(int, x.dst)] = rr
        g.rootv.items[cast(int, x.dst)] = rv
    }
    return probe
}

root :: fn(g: *Gen, r: u32) -> (u32, u32) {
    if g.rootr.items[cast(int, r)] == 0 { return r, g.ver.items[cast(int, r)] }
    return g.rootr.items[cast(int, r)], g.rootv.items[cast(int, r)]
}

chkgen :: fn(g: *Gen, x: ir.Ins) {
    rr, rv := root(g, x.a)
    if g.chke.items[cast(int, rr)] == g.epoch && g.chkv.items[cast(int, rr)] == rv + 1 { return }
    g.chke.items[cast(int, rr)] = g.epoch
    g.chkv.items[cast(int, rr)] = rv + 1
    s(g, "    W_CHKGEN(")
    u(g, cast(u64, site(g, x.site)))
    s(g, ", ")
    op(g, x.a)
    s(g, ");\n")
}

move :: fn(g: *Gen, d: u32, a: u32) {
    dt := rt(g, d)
    at := rt(g, a)
    sz := ir.size(g.tt, dt)
    if sz == 0 { return }
    if ctype(g, dt) == ctype(g, at) {
        ind(g)
        reg(g, d)
        s(g, " = ")
        op(g, a)
        s(g, ";\n")
        return
    }
    tmp := lvbegin(g, a)
    if !tmp { ind(g) }
    s(g, "memcpy(&")
    reg(g, d)
    s(g, ", &")
    lvop(g, a, tmp)
    s(g, ", ")
    si(g, sz)
    s(g, ");")
    lvend(g, tmp)
    s(g, "\n")
}

// The W_CK_*_N type token of a narrow integer type.
ck_token :: fn(g: *Gen, t: u32) -> string {
    n := ibits(g, t)
    if isgn(g, t) {
        if n == 8 { return "I8" }
        if n == 16 { return "I16" }
        return "I32"
    }
    if n == 8 { return "U8" }
    if n == 16 { return "U16" }
    return "U32"
}

op_text :: fn(op_: u8) -> string {
    switch op_ {
    case ir.OPK_ADD: return "+"
    case ir.OPK_SUB: return "-"
    case ir.OPK_MUL: return "*"
    case ir.OPK_NEG: return "unary -"
    case ir.OPK_ABS: return "abs"
    else: return "?"
    }
}

// "result of OP does not fit in T" for site k of type t.
overflow_msg :: fn(g: *Gen, st: u32, t: u32) {
    b: Buf
    bs(&b, g.a, "result of ")
    bs(&b, g.a, op_text(g.m.sites.items[cast(int, st)].op))
    bs(&b, g.a, " does not fit in ")
    nm := types.name(g.tt, t, g.a)
    bs(&b, g.a, nm)
    str.free(g.a, nm)
    u(g, cast(u64, textb(g, vec.view(&b))))
    s(g, ", ")
    u(g, cast(u64, b.n))
    vec.free(&b, g.a)
}

trap_call :: fn(g: *Gen, x: ir.Ins) {
    s(g, "w_trap(")
    u(g, cast(u64, site(g, x.site)))
    s(g, ", ")
}

arith :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if is_float_t(g, t) {
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        op(g, x.a)
        if x.op == .add { s(g, " + ") } else if x.op == .sub { s(g, " - ") } else { s(g, " * ") }
        op(g, x.b)
        s(g, ";\n")
        return
    }
    s(g, "    if (W_UNLIKELY(")
    nm := "ADD"
    if x.op == .sub { nm = "SUB" } else if x.op == .mul { nm = "MUL" }
    if ibits(g, t) == 64 {
        s(g, "W_CK_")
        s(g, nm)
        if isgn(g, t) { s(g, "_S(") } else { s(g, "_U(") }
    } else {
        s(g, "W_CK_")
        s(g, nm)
        s(g, "_N(")
        s(g, ck_token(g, t))
        s(g, ", ")
    }
    reg(g, x.dst)
    s(g, ", ")
    op(g, x.a)
    s(g, ", ")
    op(g, x.b)
    s(g, "))) ")
    trap_call(g, x)
    overflow_msg(g, x.site, t)
    s(g, ");\n")
}

checked_op :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    nm := "ADD"
    if x.op == .subc { nm = "SUB" } else if x.op == .mulc { nm = "MUL" }
    ind(g)
    if needed(g, x.c) {
        reg(g, x.c)
        s(g, " = !")
    } else {
        s(g, "(void)")
    }
    if ibits(g, t) == 64 {
        s(g, "W_CK_")
        s(g, nm)
        if isgn(g, t) { s(g, "_S(") } else { s(g, "_U(") }
    } else {
        s(g, "W_CK_")
        s(g, nm)
        s(g, "_N(")
        s(g, ck_token(g, t))
        s(g, ", ")
    }
    reg(g, x.dst)
    s(g, ", ")
    op(g, x.a)
    s(g, ", ")
    op(g, x.b)
    s(g, ");\n")
}

// The minimum of signed integer type t as a literal of t.
min_lit :: fn(g: *Gen, t: u32) {
    n := ibits(g, t)
    lit(g, t, cast(u64, 1) << cast(u64, n - 1))
}

divide :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if is_float_t(g, t) {
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        op(g, x.a)
        s(g, " / ")
        op(g, x.b)
        s(g, ";\n")
        return
    }
    is64 := ibits(g, t) == 64
    sg := isgn(g, t)
    k := site(g, x.site)
    s(g, "    if (W_UNLIKELY(")
    if is64 {
        s(g, "W_ISZ(")
        op(g, x.b)
        s(g, ")")
    } else {
        op(g, x.b)
        s(g, " == 0")
    }
    s(g, ")) w_trap(")
    u(g, cast(u64, k))
    s(g, ", ")
    if x.op == .div { text_args(g, "division by zero") } else { text_args(g, "remainder by zero") }
    s(g, ");\n")
    if sg {
        s(g, "    if (W_UNLIKELY(")
        if is64 {
            s(g, "W_EQ(")
            op(g, x.b)
            s(g, ", W_IS(-1)) && W_EQ(")
            op(g, x.a)
            s(g, ", ")
            min_lit(g, t)
            s(g, ")")
        } else {
            op(g, x.b)
            s(g, " == -1 && ")
            op(g, x.a)
            s(g, " == ")
            min_lit(g, t)
        }
        s(g, ")) w_trap(")
        u(g, cast(u64, k))
        s(g, ", ")
        b: Buf
        n := ibits(g, t)
        if n == 64 { bs(&b, g.a, "-9223372036854775808") } else { bi(&b, g.a, -bitcast(i64, cast(u64, 1) << cast(u64, n - 1))) }
        if x.op == .div { bs(&b, g.a, " / -1 does not fit in ") } else { bs(&b, g.a, " % -1 does not fit in ") }
        nm := types.name(g.tt, t, g.a)
        bs(&b, g.a, nm)
        str.free(g.a, nm)
        u(g, cast(u64, textb(g, vec.view(&b))))
        s(g, ", ")
        u(g, cast(u64, b.n))
        vec.free(&b, g.a)
        s(g, ");\n")
    }
    if !needed(g, x.dst) { return }
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    if is64 {
        if x.op == .div { s(g, "W_DIV_") } else { s(g, "W_REM_") }
        if sg { s(g, "S(") } else { s(g, "U(") }
        op(g, x.a)
        s(g, ", ")
        op(g, x.b)
        s(g, ");\n")
    } else {
        s(g, "(")
        s(g, ctype(g, t))
        s(g, ")(")
        op(g, x.a)
        if x.op == .div { s(g, " / ") } else { s(g, " % ") }
        op(g, x.b)
        s(g, ");\n")
    }
}

unary :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if is_float_t(g, t) {
        ind(g)
        reg(g, x.dst)
        if x.op == .neg {
            s(g, " = -")
            op(g, x.a)
        } else if is_f32(g, t) {
            s(g, " = (float)fabs(")
            op(g, x.a)
            s(g, ")")
        } else {
            s(g, " = fabs(")
            op(g, x.a)
            s(g, ")")
        }
        s(g, ";\n")
        return
    }
    is64 := ibits(g, t) == 64
    sg := isgn(g, t)
    s(g, "    if (W_UNLIKELY(")
    if !sg {
        // unsigned neg traps unless 0 (abs of unsigned is rejected by the checker)
        if is64 {
            s(g, "!W_ISZ(")
            op(g, x.a)
            s(g, ")")
        } else {
            op(g, x.a)
            s(g, " != 0")
        }
    } else if is64 {
        s(g, "W_EQ(")
        op(g, x.a)
        s(g, ", ")
        min_lit(g, t)
        s(g, ")")
    } else {
        op(g, x.a)
        s(g, " == ")
        min_lit(g, t)
    }
    s(g, ")) ")
    trap_call(g, x)
    overflow_msg(g, x.site, t)
    s(g, ");\n")
    if !needed(g, x.dst) { return }
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    if !sg {
        op(g, x.a)
    } else if x.op == .neg {
        if is64 {
            s(g, "W_NEGW_S(")
            op(g, x.a)
            s(g, ")")
        } else {
            s(g, "(")
            s(g, ctype(g, t))
            s(g, ")-")
            op(g, x.a)
        }
    } else if is64 {
        s(g, "W_ISNEG(")
        op(g, x.a)
        s(g, ") ? W_NEGW_S(")
        op(g, x.a)
        s(g, ") : ")
        op(g, x.a)
    } else {
        s(g, "(")
        s(g, ctype(g, t))
        s(g, ")(")
        op(g, x.a)
        s(g, " < 0 ? -")
        op(g, x.a)
        s(g, " : ")
        op(g, x.a)
        s(g, ")")
    }
    s(g, ";\n")
}

wrapping :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    if is_float_t(g, t) {
        // min, max (builtin.minmax.float)
        if is_f32(g, t) { s(g, "(float)") }
        if x.op == .min { s(g, "w_fmin(") } else { s(g, "w_fmax(") }
        op(g, x.a)
        s(g, ", ")
        op(g, x.b)
        s(g, ");\n")
        return
    }
    sg := isgn(g, t)
    if ibits(g, t) == 64 {
        switch x.op {
        case .addw: s(g, "W_ADDW_")
        case .subw: s(g, "W_SUBW_")
        case .mulw: s(g, "W_MULW_")
        case .min: s(g, "W_MIN_")
        case .max: s(g, "W_MAX_")
        case .and_: s(g, "W_AND(")
        case .or_: s(g, "W_OR(")
        else: s(g, "W_XOR(")
        }
        if x.op == .addw || x.op == .subw || x.op == .mulw || x.op == .min || x.op == .max {
            if sg { s(g, "S(") } else { s(g, "U(") }
        }
        op(g, x.a)
        s(g, ", ")
        op(g, x.b)
        s(g, ");\n")
        return
    }
    ct := ctype(g, t)
    switch x.op {
    case .min, .max:
        op(g, x.a)
        if x.op == .min { s(g, " < ") } else { s(g, " > ") }
        op(g, x.b)
        s(g, " ? ")
        op(g, x.a)
        s(g, " : ")
        op(g, x.b)
    case .and_, .or_, .xor:
        s(g, "(")
        s(g, ct)
        s(g, ")(")
        op(g, x.a)
        if x.op == .and_ { s(g, " & ") } else if x.op == .or_ { s(g, " | ") } else { s(g, " ^ ") }
        op(g, x.b)
        s(g, ")")
    else:
        // in unsigned arithmetic (no promotion to int, no signed overflow)
        s(g, "(")
        s(g, ct)
        s(g, ")(w_u32)((w_u32)")
        op(g, x.a)
        if x.op == .addw { s(g, " + (w_u32)") } else if x.op == .subw { s(g, " - (w_u32)") } else { s(g, " * (w_u32)") }
        op(g, x.b)
        s(g, ")")
    }
    s(g, ";\n")
}

shift :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    n := ibits(g, t)
    bt := rt(g, x.b)
    b64 := ibits(g, bt) == 64
    bsg := isgn(g, bt)
    k := site(g, x.site)
    // the check (a constant count is checked here)
    if is_const(g, x.b) {
        c := g.cbits.items[cast(int, x.b)]
        if bsg && bitcast(i64, c) < 0 || c >= cast(u64, n) {
            s(g, "    w_trap_shift(")
            u(g, cast(u64, k))
            s(g, ", ")
            op_u64(g, x.b)
            if bsg { s(g, ", 1, ") } else { s(g, ", 0, ") }
            type_text(g, t)
            s(g, ");\n")
            return
        }
    } else {
        shift_check(g, x, n, b64, bsg, k)
    }
    shift_value(g, x, n, b64)
}

shift_check :: fn(g: *Gen, x: ir.Ins, n: int, b64: bool, bsg: bool, k: u32) {
    t := x.ty
    s(g, "    if (W_UNLIKELY(")
    if bsg {
        if b64 {
            s(g, "W_ISNEG(")
            op(g, x.b)
            s(g, ") || ")
        } else {
            op(g, x.b)
            s(g, " < 0 || ")
        }
    }
    if b64 {
        if bsg { s(g, "W_GE_S(") } else { s(g, "W_GE_U(") }
        op(g, x.b)
        if bsg { s(g, ", W_IS(") } else { s(g, ", W_IU(") }
        u(g, cast(u64, n))
        s(g, "))")
    } else {
        op(g, x.b)
        s(g, " >= ")
        u(g, cast(u64, n))
    }
    s(g, ")) w_trap_shift(")
    u(g, cast(u64, k))
    s(g, ", ")
    op_u64(g, x.b)
    if bsg { s(g, ", 1, ") } else { s(g, ", 0, ") }
    type_text(g, t)
    s(g, ");\n")
}

shift_value :: fn(g: *Gen, x: ir.Ins, n: int, b64: bool) {
    t := x.ty
    if !needed(g, x.dst) { return }
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    cnt := ""
    if b64 { cnt = "(int)W_LO(" } else { cnt = "(int)(" }
    sg := isgn(g, t)
    if n == 64 {
        if x.op == .shl { s(g, "W_SHL_") } else { s(g, "W_SHR_") }
        if sg { s(g, "S(") } else { s(g, "U(") }
        op(g, x.a)
        s(g, ", ")
        s(g, cnt)
        op(g, x.b)
        s(g, "));\n")
        return
    }
    ct := ctype(g, t)
    s(g, "(")
    s(g, ct)
    s(g, ")")
    if x.op == .shl {
        s(g, "(w_u32)((w_u32)")
        op(g, x.a)
        s(g, " << ")
        s(g, cnt)
        op(g, x.b)
        s(g, "))")
    } else if !sg {
        s(g, "(")
        op(g, x.a)
        s(g, " >> ")
        s(g, cnt)
        op(g, x.b)
        s(g, "))")
    } else {
        s(g, "(")
        op(g, x.a)
        s(g, " < 0 ? ~(~")
        op(g, x.a)
        s(g, " >> ")
        s(g, cnt)
        op(g, x.b)
        s(g, ")) : ")
        op(g, x.a)
        s(g, " >> ")
        s(g, cnt)
        op(g, x.b)
        s(g, ")))")
    }
    s(g, ";\n")
}

compare :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    tt := g.tt
    k := types.kind(tt, types.base(tt, t))
    c := ""
    switch x.op {
    case .eq: c = " == "
    case .ne: c = " != "
    case .lt: c = " < "
    case .le: c = " <= "
    case .gt: c = " > "
    else: c = " >= "
    }
    if k == .string {
        if !needed(g, x.dst) {
            // only the generation checks remain
            s(g, "    if (W_EQ(")
            op(g, x.a)
            s(g, ".len, ")
            op(g, x.b)
            s(g, ".len) && !W_ISZ(")
            op(g, x.a)
            s(g, ".len)) (void)w_streq(")
            op(g, x.a)
            s(g, ", ")
            op(g, x.b)
            s(g, ", ")
            u(g, cast(u64, site(g, x.site)))
            s(g, ");\n")
            return
        }
        ind(g)
        reg(g, x.dst)
        if x.op == .eq { s(g, " = (") } else { s(g, " = !(") }
        s(g, "W_EQ(")
        op(g, x.a)
        s(g, ".len, ")
        op(g, x.b)
        s(g, ".len) && (W_ISZ(")
        op(g, x.a)
        s(g, ".len) || w_streq(")
        op(g, x.a)
        s(g, ", ")
        op(g, x.b)
        s(g, ", ")
        u(g, cast(u64, site(g, x.site)))
        s(g, ")));\n")
        return
    }
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    switch k {
    case .ptr:
        op(g, x.a)
        s(g, ".addr")
        s(g, c)
        op(g, x.b)
        s(g, ".addr;\n")
        return
    case .any:
        if x.op == .eq { s(g, "(") } else { s(g, "!(") }
        op(g, x.a)
        s(g, ".addr == ")
        op(g, x.b)
        s(g, ".addr && ")
        op(g, x.a)
        s(g, ".tid == ")
        op(g, x.b)
        s(g, ".tid);\n")
        return
    case .rawptr:
        if x.op == .eq || x.op == .ne {
            op(g, x.a)
            s(g, c)
            op(g, x.b)
        } else {
            s(g, "(size_t)")
            op(g, x.a)
            s(g, c)
            s(g, "(size_t)")
            op(g, x.b)
        }
        s(g, ";\n")
        return
    case .func:
        op(g, x.a)
        s(g, c)
        op(g, x.b)
        s(g, ";\n")
        return
    else:
    }
    if is_float_t(g, t) || ibits(g, t) < 64 {
        op(g, x.a)
        s(g, c)
        op(g, x.b)
        s(g, ";\n")
        return
    }
    switch x.op {
    case .eq: s(g, "W_EQ(")
    case .ne: s(g, "W_NE(")
    case .lt: s(g, "W_LT_")
    case .le: s(g, "W_LE_")
    case .gt: s(g, "W_GT_")
    else: s(g, "W_GE_")
    }
    if x.op != .eq && x.op != .ne {
        if isgn(g, t) { s(g, "S(") } else { s(g, "U(") }
    }
    op(g, x.a)
    s(g, ", ")
    op(g, x.b)
    s(g, ");\n")
}

// ---- conversions -----------------------------------------------------------------------------

// The value range of integer type t as (min, max) in i64/u64 bits, with
// the signedness: for unsigned types min = 0.
int_range :: fn(g: *Gen, t: u32) -> (i64, u64) {
    n := ibits(g, t)
    if isgn(g, t) {
        if n == 64 { return -9223372036854775807 - 1, 0x7FFF_FFFF_FFFF_FFFF }
        return -bitcast(i64, cast(u64, 1) << cast(u64, n - 1)), (cast(u64, 1) << cast(u64, n - 1)) - 1
    }
    if n == 64 { return 0, 0xFFFF_FFFF_FFFF_FFFF }
    return 0, (cast(u64, 1) << cast(u64, n)) - 1
}

is_enum_t :: fn(g: *Gen, t: u32) -> bool { return types.kind(g.tt, types.base(g.tt, t)) == .enum_t }

is_rune_t :: fn(g: *Gen, t: u32) -> bool { return types.kind(g.tt, types.base(g.tt, t)) == .rune }

// Does cast(dt, value of type st) need a check?
cast_checks :: fn(g: *Gen, st: u32, dt: u32) -> bool {
    sc := ir.class(g.tt, st)
    dc := ir.class(g.tt, dt)
    if sc == .agg || dc == .agg { return false }
    if sc == .float_ { return dc == .int_ }
    if dc == .float_ { return false }
    if is_enum_t(g, dt) || is_rune_t(g, dt) { return true }
    slo, shi := int_range(g, st)
    dlo, dhi := int_range(g, dt)
    return slo < dlo || shi > dhi
}

conv :: fn(g: *Gen, x: ir.Ins) {
    st := rt(g, x.a)
    dt := x.ty
    tt := g.tt
    sc := ir.class(tt, st)
    dc := ir.class(tt, dt)
    if sc == .agg || dc == .agg {
        move(g, x.dst, x.a)
        return
    }
    if sc == .int_ && dc == .float_ {
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        if ibits(g, st) == 64 {
            if is_f32(g, dt) { s(g, "W_TOF32_") } else { s(g, "W_TOF64_") }
            if isgn(g, st) { s(g, "S(") } else { s(g, "U(") }
            op(g, x.a)
            s(g, ")")
        } else {
            if is_f32(g, dt) { s(g, "(float)") } else { s(g, "(double)") }
            op(g, x.a)
        }
        s(g, ";\n")
        return
    }
    if sc == .float_ && dc == .float_ {
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        if is_f32(g, dt) == is_f32(g, st) {
            op(g, x.a)
        } else if is_f32(g, dt) {
            s(g, "w_f64_to_f32(")
            op(g, x.a)
            s(g, ")")
        } else {
            s(g, "(double)")
            op(g, x.a)
        }
        s(g, ";\n")
        return
    }
    k := site(g, x.site)
    if sc == .float_ {
        // float -> integer: NaN and range checks, then the C conversion
        n := ibits(g, dt)
        sg := isgn(g, dt)
        s(g, "    { double w_f = ")
        op(g, x.a)
        s(g, ";\n      if (W_UNLIKELY(w_f != w_f)) w_trap_fcast(")
        u(g, cast(u64, k))
        if is_f32(g, st) { s(g, ", w_f, 32, 1, ") } else { s(g, ", w_f, 64, 1, ") }
        type_text(g, dt)
        s(g, ");\n      if (W_UNLIKELY(!(w_f ")
        if sg && n == 64 {
            s(g, ">= -")
            pow2(g, n - 1)
            s(g, " && w_f < ")
            pow2(g, n - 1)
        } else if sg {
            // (values in (-2^(n-1) - 1, -2^(n-1)) truncate to the minimum)
            s(g, "> -")
            pow2(g, n - 1)
            s(g, " - 1.0 && w_f < ")
            pow2(g, n - 1)
        } else {
            s(g, "> -1.0 && w_f < ")
            pow2(g, n)
        }
        s(g, "))) w_trap_fcast(")
        u(g, cast(u64, k))
        if is_f32(g, st) { s(g, ", w_f, 32, 0, ") } else { s(g, ", w_f, 64, 0, ") }
        type_text(g, dt)
        s(g, ");\n")
        if needed(g, x.dst) {
            s(g, "      ")
            reg(g, x.dst)
            s(g, " = ")
            if n == 64 {
                if sg { s(g, "W_F2S(w_f)") } else { s(g, "W_F2U(w_f)") }
            } else {
                s(g, "(")
                s(g, ctype(g, dt))
                s(g, ")w_f")
            }
            s(g, ";\n")
        }
        s(g, "    }\n")
        return
    }
    // integer -> integer
    slo, shi := int_range(g, st)
    dlo, dhi := int_range(g, dt)
    ssg := isgn(g, st)
    checks := cast_checks(g, st, dt)
    if checks {
        // the value as a 64-bit integer of the source's signedness
        s(g, "    { ")
        if ssg { s(g, "w_i64 w_v = ") } else { s(g, "w_u64 w_v = ") }
        if ssg { op_i64(g, x.a) } else { op_u64(g, x.a) }
        s(g, ";\n      if (W_UNLIKELY(0")
        if slo < dlo {
            // only signed sources reach below 0
            s(g, " || W_LT_S(w_v, ")
            lit(g, types.T_I64, bitcast(u64, dlo))
            s(g, ")")
        }
        if shi > dhi {
            if ssg {
                s(g, " || W_GT_S(w_v, ")
                lit(g, types.T_I64, dhi)
            } else {
                s(g, " || W_GT_U(w_v, ")
                lit(g, types.T_U64, dhi)
            }
            s(g, ")")
        }
        s(g, ")) w_trap_cast(")
        u(g, cast(u64, k))
        if ssg { s(g, ", W_S2U(w_v), 1, 0, ") } else { s(g, ", w_v, 0, 0, ") }
        type_text(g, dt)
        s(g, ");\n")
        if is_enum_t(g, dt) {
            enum_check(g, dt, ssg, k)
        } else if is_rune_t(g, dt) {
            cmpk := "W_GT_U"
            if ssg { cmpk = "W_GT_S" }
            ge := "W_GE_U"
            le := "W_LE_U"
            if ssg {
                ge = "W_GE_S"
                le = "W_LE_S"
            }
            kl := "W_IU("
            ks := "U)"
            if ssg {
                kl = "W_IS("
                ks = ")"
            }
            s(g, "      if (W_UNLIKELY(")
            s(g, cmpk)
            s(g, "(w_v, ")
            s(g, kl)
            s(g, "1114111")
            s(g, ks)
            s(g, ") || (")
            s(g, ge)
            s(g, "(w_v, ")
            s(g, kl)
            s(g, "55296")
            s(g, ks)
            s(g, ") && ")
            s(g, le)
            s(g, "(w_v, ")
            s(g, kl)
            s(g, "57343")
            s(g, ks)
            s(g, ")))) w_trap_cast(")
            u(g, cast(u64, k))
            if ssg { s(g, ", W_S2U(w_v), 1, 2, ") } else { s(g, ", w_v, 0, 2, ") }
            type_text(g, dt)
            s(g, ");\n")
        }
        s(g, "    }\n")
    }
    if !needed(g, x.dst) { return }
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    int_convert(g, x.a, dt)
    s(g, ";\n")
}

// 2^n as a C double literal.
pow2 :: fn(g: *Gen, n: int) {
    x := 1.0
    for i in 0..n { x *= 2.0 }
    buf: [40]u8
    k := flt.format(x, 64, buf[..])
    bput(g.out, g.a, buf[..k])
}

// The enum membership check of w_v (cast to enum dt).
enum_check :: fn(g: *Gen, dt: u32, ssg: bool, k: u32) {
    tt := g.tt
    bt := types.base(tt, dt)
    n := types.count(tt, bt)
    vals: vec.Vec(i64)
    defer vec.free(&vals, g.a)
    dsg := isgn(g, dt)
    for i in 0..n {
        v := types.member(tt, bt, i).value
        bits := ibits(g, dt)
        if bits < 64 {
            mask := (cast(u64, 1) << cast(u64, bits)) - 1
            v = v & mask
            if dsg && v >> cast(u64, bits - 1) != 0 { v |= ~mask }
        }
        vec.push(&vals, g.a, bitcast(i64, v))
    }
    // sort (insertion) and merge into ranges
    for i in 1..vals.n {
        x := vals.items[i]
        j := i - 1
        while j >= 0 && greater(vals.items[j], x, dsg) {
            vals.items[j + 1] = vals.items[j]
            j -= 1
        }
        vals.items[j + 1] = x
    }
    s(g, "      if (W_UNLIKELY(!(0")
    i := 0
    while i < vals.n {
        lo := vals.items[i]
        hi := lo
        while i + 1 < vals.n && vals.items[i + 1] == hi + 1 {
            i += 1
            hi = vals.items[i]
        }
        i += 1
        lt := types.T_I64
        if !ssg { lt = types.T_U64 }
        cmp := "U"
        if ssg { cmp = "S" }
        if lo == hi {
            s(g, " || W_EQ(w_v, ")
            lit(g, lt, bitcast(u64, lo))
            s(g, ")")
        } else if !ssg && lo == 0 {
            // (an unsigned value is never below 0: gcc's -Wtype-limits)
            s(g, " || W_LE_U(w_v, ")
            lit(g, lt, bitcast(u64, hi))
            s(g, ")")
        } else {
            s(g, " || (W_GE_")
            s(g, cmp)
            s(g, "(w_v, ")
            lit(g, lt, bitcast(u64, lo))
            s(g, ") && W_LE_")
            s(g, cmp)
            s(g, "(w_v, ")
            lit(g, lt, bitcast(u64, hi))
            s(g, "))")
        }
    }
    s(g, "))) w_trap_cast(")
    u(g, cast(u64, k))
    if ssg { s(g, ", W_S2U(w_v), 1, 1, ") } else { s(g, ", w_v, 0, 1, ") }
    type_text(g, dt)
    s(g, ");\n")
}

// a > b (the insertion sort above moves greater elements up: ascending).
greater :: fn(a: i64, b: i64, sg: bool) -> bool {
    if sg { return a > b }
    return bitcast(u64, a) > bitcast(u64, b)
}

// The value of integer register a converted to integer type dt (in range).
int_convert :: fn(g: *Gen, a: u32, dt: u32) {
    st := rt(g, a)
    s64 := ibits(g, st) == 64
    d64 := ibits(g, dt) == 64
    if s64 && d64 {
        if isgn(g, st) == isgn(g, dt) {
            op(g, a)
        } else if isgn(g, dt) {
            s(g, "W_U2S(")
            op(g, a)
            s(g, ")")
        } else {
            s(g, "W_S2U(")
            op(g, a)
            s(g, ")")
        }
        return
    }
    if d64 {
        if isgn(g, dt) { op_i64(g, a) } else { op_u64(g, a) }
        return
    }
    s(g, "(")
    s(g, ctype(g, dt))
    s(g, ")")
    if s64 {
        if isgn(g, dt) && ibits(g, dt) == 32 {
            s(g, "(w_i32)W_LO(")
        } else {
            s(g, "W_LO(")
        }
        op(g, a)
        s(g, ")")
    } else {
        op(g, a)
    }
}

trunc_op :: fn(g: *Gen, x: ir.Ins) {
    st := rt(g, x.a)
    dt := x.ty
    ind(g)
    reg(g, x.dst)
    s(g, " = ")
    if ibits(g, dt) == 64 {
        int_convert(g, x.a, dt)
    } else {
        s(g, "(")
        s(g, ctype(g, dt))
        s(g, ")")
        if ibits(g, st) == 64 {
            s(g, "W_LO(")
            op(g, x.a)
            s(g, ")")
        } else {
            s(g, "(w_u32)")
            op(g, x.a)
        }
    }
    s(g, ";\n")
}

// ---- aggregates ------------------------------------------------------------------------------

extract :: fn(g: *Gen, x: ir.Ins) {
    dt := rt(g, x.dst)
    sz := ir.size(g.tt, dt)
    if sz == 0 { return }
    g.path.n = 0
    p := resolve(g, rt(g, x.a), cast(i64, x.b), dt)
    if p != PATH_FAIL {
        ind(g)
        reg(g, x.dst)
        s(g, " = ")
        if p == PATH_ADDR {
            if isgn(g, dt) { s(g, "W_U2S(W_P2U(") } else { s(g, "(W_P2U(") }
        } else if p == PATH_SIGN {
            if isgn(g, dt) { s(g, "W_U2S((") } else { s(g, "W_S2U((") }
        }
        op(g, x.a)
        bput(g.out, g.a, vec.view(&g.path))
        if p != PATH_SAME { s(g, "))") }
        s(g, ";\n")
        return
    }
    tmp := lvbegin(g, x.a)
    if !tmp { ind(g) }
    s(g, "memcpy(&")
    reg(g, x.dst)
    s(g, ", (const unsigned char *)&")
    lvop(g, x.a, tmp)
    s(g, " + ")
    u(g, cast(u64, x.b))
    s(g, ", ")
    si(g, sz)
    s(g, ");")
    lvend(g, tmp)
    s(g, "\n")
}

insert :: fn(g: *Gen, x: ir.Ins) {
    vt := rt(g, x.a)
    sz := ir.size(g.tt, vt)
    if sz == 0 { return }
    g.path.n = 0
    p := resolve(g, rt(g, x.dst), cast(i64, x.b), vt)
    if p != PATH_FAIL {
        ind(g)
        reg(g, x.dst)
        bput(g.out, g.a, vec.view(&g.path))
        s(g, " = ")
        if p == PATH_ADDR {
            if isgn(g, vt) { s(g, "W_U2P(W_S2U(") } else { s(g, "(W_U2P(") }
        } else if p == PATH_SIGN {
            if isgn(g, vt) { s(g, "W_S2U((") } else { s(g, "W_U2S((") }
        }
        op(g, x.a)
        if p != PATH_SAME { s(g, "))") }
        s(g, ";\n")
        return
    }
    tmp := lvbegin(g, x.a)
    if !tmp { ind(g) }
    s(g, "memcpy((unsigned char *)&")
    reg(g, x.dst)
    s(g, " + ")
    u(g, cast(u64, x.b))
    s(g, ", &")
    lvop(g, x.a, tmp)
    s(g, ", ")
    si(g, sz)
    s(g, ");")
    lvend(g, tmp)
    s(g, "\n")
}

// extracti (dst = a[b]) and inserti (dst[b] = a).
elem_op :: fn(g: *Gen, x: ir.Ins, put: bool) {
    at := rt(g, x.dst)
    if !put { at = rt(g, x.a) }
    et := types.get(g.tt, types.base(g.tt, at)).elem
    es := ir.size(g.tt, et)
    if es == 0 { return }
    if rep(g, at) == REP_ARRAY {
        ind(g)
        if put {
            reg(g, x.dst)
            s(g, ".a[")
            op_idx(g, x.b)
            s(g, "] = ")
            op(g, x.a)
        } else {
            reg(g, x.dst)
            s(g, " = ")
            op(g, x.a)
            s(g, ".a[")
            op_idx(g, x.b)
            s(g, "]")
        }
        s(g, ";\n")
        return
    }
    if put {
        tmp := lvbegin(g, x.a)
        if !tmp { ind(g) }
        s(g, "memcpy((unsigned char *)&")
        reg(g, x.dst)
        s(g, " + ")
        op_idx(g, x.b)
        s(g, " * ")
        si(g, es)
        s(g, ", &")
        lvop(g, x.a, tmp)
        s(g, ", ")
        si(g, es)
        s(g, ");")
        lvend(g, tmp)
        s(g, "\n")
        return
    }
    tmp := lvbegin(g, x.a)
    if !tmp { ind(g) }
    s(g, "memcpy(&")
    reg(g, x.dst)
    s(g, ", (const unsigned char *)&")
    lvop(g, x.a, tmp)
    s(g, " + ")
    op_idx(g, x.b)
    s(g, " * ")
    si(g, es)
    s(g, ", ")
    si(g, es)
    s(g, ");")
    lvend(g, tmp)
    s(g, "\n")
}

// ---- memory ----------------------------------------------------------------------------------

store :: fn(g: *Gen, x: ir.Ins) {
    sz := ir.size(g.tt, x.ty)
    if sz == 0 { return }
    if x.c == 0 {
        s(g, "    memset(")
        op(g, x.a)
        s(g, ".addr")
        if x.b != 0 {
            s(g, " + ")
            u(g, cast(u64, x.b))
        }
        s(g, ", 0, ")
        si(g, sz)
        s(g, ");\n")
        return
    }
    tmp := lvbegin(g, x.c)
    if !tmp { ind(g) }
    s(g, "memcpy(")
    op(g, x.a)
    s(g, ".addr")
    if x.b != 0 {
        s(g, " + ")
        u(g, cast(u64, x.b))
    }
    s(g, ", &")
    lvop(g, x.c, tmp)
    s(g, ", ")
    si(g, sz)
    s(g, ");")
    lvend(g, tmp)
    s(g, "\n")
}

// dst.addr = a.addr + off; gen; hoff + off (off: the C expression in g.path).
ref_fields :: fn(g: *Gen, d: u32, a: u32, off: []u8) {
    ind(g)
    same := ctype(g, rt(g, d)) == ctype(g, rt(g, a))
    if same && d != a {
        reg(g, d)
        s(g, " = ")
        op(g, a)
        s(g, "; ")
    }
    reg(g, d)
    s(g, ".addr = ")
    op(g, a)
    s(g, ".addr")
    if len(off) > 0 {
        s(g, " + ")
        bput(g.out, g.a, off)
    }
    if !same {
        s(g, "; ")
        reg(g, d)
        s(g, ".gen = ")
        op(g, a)
        s(g, ".gen")
    }
    s(g, "; ")
    reg(g, d)
    s(g, ".hoff = ")
    op(g, a)
    s(g, ".hoff")
    if len(off) > 0 {
        s(g, " + (w_u32)(")
        bput(g.out, g.a, off)
        s(g, ")")
    }
    s(g, ";\n")
}

refoff :: fn(g: *Gen, x: ir.Ins) {
    g.path.n = 0
    if x.b != 0 {
        bu(&g.path, g.a, cast(u64, x.b))
        bs(&g.path, g.a, "U")
    }
    o := g.path.items[..g.path.n]
    ref_fields(g, x.dst, x.a, o)
}

refidx :: fn(g: *Gen, x: ir.Ins) {
    et := types.get(g.tt, types.base(g.tt, rt(g, x.dst))).elem
    es := ir.size(g.tt, et)
    off := index_expr(g, x.b, es)
    ref_fields(g, x.dst, x.a, sbytes(off))
}

// "IDX * es" as a string ("" when es is 0).
index_expr :: fn(g: *Gen, r: u32, es: i64) -> string {
    if es == 0 { return "" }
    b: Buf
    o := g.out
    g.out = &b
    op_idx(g, r)
    if es != 1 {
        s(g, " * ")
        si(g, es)
    }
    g.out = o
    res := to_string(g.fa, vec.view(&b))
    vec.free(&b, g.a)
    return res
}

subslice :: fn(g: *Gen, x: ir.Ins) {
    dt := types.base(g.tt, rt(g, x.dst))
    es: i64 = 1
    if types.kind(g.tt, dt) != .string { es = ir.size(g.tt, types.get(g.tt, dt).elem) }
    off := ""
    if !is_zero(g, x.b) { off = index_expr(g, x.b, es) }
    d := x.dst
    a := x.a
    ind(g)
    reg(g, d)
    s(g, ".addr = ")
    op(g, a)
    s(g, ".addr")
    if off != "" {
        s(g, " + ")
        s(g, off)
    }
    s(g, "; ")
    if d != a {
        reg(g, d)
        s(g, ".gen = ")
        op(g, a)
        s(g, ".gen; ")
    }
    reg(g, d)
    s(g, ".hoff = ")
    op(g, a)
    s(g, ".hoff")
    if off != "" {
        s(g, " + (w_u32)(")
        s(g, off)
        s(g, ")")
    }
    s(g, "; ")
    reg(g, d)
    s(g, ".len = W_SUBW_U(")
    op_u64(g, x.c)
    s(g, ", ")
    op_u64(g, x.b)
    s(g, ");\n")
}

// ---- checks and traps ------------------------------------------------------------------------

check_op :: fn(g: *Gen, x: ir.Ins) {
    st := g.m.sites.items[cast(int, x.site)]
    k := site(g, x.site)
    msg := "check failed"
    switch st.kind {
    case .assert_: msg = "assertion failed"
    case .audit_: msg = "audit failed"
    case .requires_: msg = "precondition failed"
    case .ensures_: msg = "postcondition failed"
    case .unwrap: msg = "unwrap of none"
    case .placeholder: msg = "return with _ and an ok error"
    else:
    }
    s(g, "    if (W_UNLIKELY(!")
    op(g, x.a)
    if st.kind == .requires_ {
        s(g, ")) w_trap_cs(")
        u(g, cast(u64, k))
        s(g, ", ")
        text_args(g, msg)
        s(g, ", w_csv);\n")
        return
    }
    s(g, ")) w_trap(")
    u(g, cast(u64, k))
    s(g, ", ")
    text_args(g, msg)
    s(g, ");\n")
}

trap_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    st := m.sites.items[cast(int, x.site)]
    k := site(g, x.site)
    if st.kind == .unsupported {
        s(g, "    w_trap(")
        u(g, cast(u64, k))
        s(g, ", ")
        text_args(g, "w1 could not lower this function (a w1 bug)")
        s(g, ");\n")
        return
    }
    if !st.has_fmt {
        msg := ""
        if st.kind == .assert_ { msg = "assertion failed" } else if st.kind == .audit_ { msg = "audit failed" }
        s(g, "    w_trap(")
        u(g, cast(u64, k))
        s(g, ", ")
        text_args(g, msg)
        s(g, ");\n")
        return
    }
    f := ir.data_bytes(m, st.fmt, st.fmt_len)
    n := ir.list_len(m, x.a)
    karg := 0
    i := 0
    start := 0
    while i < len(f) {
        if f[i] == '%' {
            if i + 1 < len(f) && f[i + 1] == '%' {
                chunk(g, st.fmt, start, i + 1)
                i += 2
                start = i
                continue
            }
            chunk(g, st.fmt, start, i)
            if karg < n {
                format_arg(g, ir.list_at(m, x.a, karg))
                karg += 1
            }
            i += 1
            start = i
            continue
        }
        i += 1
    }
    chunk(g, st.fmt, start, len(f))
    s(g, "    w_trap_msg(")
    u(g, cast(u64, k))
    s(g, ");\n")
}

chunk :: fn(g: *Gen, fmt: u32, i: int, j: int) {
    if j <= i { return }
    s(g, "    w_mb_t(")
    u(g, cast(u64, fmt) + cast(u64, i))
    s(g, ", ")
    u(g, cast(u64, j - i))
    s(g, ");\n")
}

// Formats register r per trap.format.values.
format_arg :: fn(g: *Gen, r: u32) {
    tt := g.tt
    t := rt(g, r)
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .f64:
        s(g, "    w_mb_f(")
        op(g, r)
        s(g, ", 64);\n")
    case .f32:
        s(g, "    w_mb_f((double)")
        op(g, r)
        s(g, ", 32);\n")
    case .boolean:
        s(g, "    w_mb_b(")
        op(g, r)
        s(g, ");\n")
    case .rune:
        s(g, "    w_mb_r(")
        op(g, r)
        s(g, ");\n")
    case .string:
        s(g, "    w_mb_s(")
        op(g, r)
        s(g, ");\n")
    case .error_val:
        s(g, "    w_mb_e(")
        op(g, r)
        s(g, ");\n")
    case .enum_t:
        sg := isgn(g, t)
        s(g, "    ")
        for i in 0..types.count(tt, bt) {
            mb := types.member(tt, bt, i).*
            s(g, "if (")
            if ibits(g, t) == 64 {
                s(g, "W_EQ(")
                op(g, r)
                s(g, ", ")
                lit(g, t, mb.value)
                s(g, ")")
            } else {
                op(g, r)
                s(g, " == ")
                lit(g, t, mb.value)
            }
            s(g, ") w_mb_t(")
            text_args(g, intern.name(g.c.names, mb.name))
            s(g, "); else ")
        }
        if sg {
            s(g, "w_mb_i(")
            op_i64(g, r)
        } else {
            s(g, "w_mb_u(")
            op_u64(g, r)
        }
        s(g, ");\n")
    else:
        if ir.class(tt, t) == .int_ {
            if isgn(g, t) {
                s(g, "    w_mb_i(")
                op_i64(g, r)
            } else {
                s(g, "    w_mb_u(")
                op_u64(g, r)
            }
            s(g, ");\n")
        } else {
            b: Buf
            bs(&b, g.a, "<")
            nm := types.name(tt, t, g.a)
            bs(&b, g.a, nm)
            str.free(g.a, nm)
            bs(&b, g.a, ">")
            s(g, "    w_mb_t(")
            u(g, cast(u64, textb(g, vec.view(&b))))
            s(g, ", ")
            u(g, cast(u64, b.n))
            s(g, ");\n")
            vec.free(&b, g.a)
        }
    }
}

// ---- calls -----------------------------------------------------------------------------------

// call and calli; returns whether a stack probe was emitted.
call :: fn(g: *Gen, x: ir.Ins) -> bool {
    m := g.m
    k := site(g, x.site)
    ft: u32 = 0
    callee: u32 = 0
    if x.op == .call {
        callee = x.a
        ft = m.funcs.items[cast(int, callee)].ty
    } else {
        ft = types.base(g.tt, rt(g, x.a))
    }
    probe := false
    if g.frec.items[cast(int, g.f)] != 0 {
        if x.op == .calli || g.fscc.items[cast(int, callee)] == g.fscc.items[cast(int, g.f)] { probe = true }
    }
    if g.usesw {
        s(g, "    w_us = ")
        u(g, cast(u64, k))
        s(g, "U;\n")
    }
    if x.op == .calli || g.fcs.items[cast(int, callee)] != 0 {
        s(g, "    w_cs = ")
        u(g, cast(u64, k))
        s(g, "U;\n")
    }
    if probe {
        s(g, "    if (W_UNLIKELY(W_DEEP())) w_trap_res(")
        u(g, cast(u64, k))
        s(g, ", 0);\n")
    }
    nres := ir.list_len(m, x.dst)
    sd := slot_type(g, ft)
    if x.flags & ir.IRI_DETAIL != 0 {
        nres -= 1
        dr := ir.list_at(m, x.dst, nres)
        s(g, "    memset(&")
        reg(g, dr)
        s(g, ", 0, sizeof ")
        reg(g, dr)
        s(g, ");\n")
    }
    ind(g)
    if nres > 0 && needed(g, ir.list_at(m, x.dst, 0)) {
        reg(g, ir.list_at(m, x.dst, 0))
        s(g, " = ")
    }
    if x.op == .call {
        s(g, g.fname.items[cast(int, callee)])
    } else {
        s(g, "((")
        s(g, fnptr_type(g, ft))
        s(g, ")")
        op(g, x.a)
        s(g, ")")
    }
    s(g, "(")
    n := 0
    for i in 0..ir.list_len(m, x.b) {
        if n > 0 { s(g, ", ") }
        op(g, ir.list_at(m, x.b, i))
        n += 1
    }
    for i in 1..nres {
        if n > 0 { s(g, ", ") }
        s(g, "&")
        reg(g, ir.list_at(m, x.dst, i))
        n += 1
    }
    if sd != 0 {
        if n > 0 { s(g, ", ") }
        if x.flags & ir.IRI_DETAIL != 0 {
            s(g, "&")
            reg(g, ir.list_at(m, x.dst, nres))
        } else if x.flags & ir.IRI_DFWD != 0 {
            s(g, "w_ds")
        } else {
            s(g, "0")
        }
        n += 1
    }
    s(g, ");\n")
    return probe
}

foreign_call :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    tt := g.tt
    ft := x.ty
    sym := to_string(g.fa, ir.data_bytes(m, x.a, x.c))
    direct := declare_foreign(g, sym, ft)
    if g.usesw {
        s(g, "    w_us = ")
        u(g, cast(u64, site(g, x.site)))
        s(g, "U;\n")
    }
    ind(g)
    if !direct {
        // through a volatile pointer to the W view of the type (gcc rejects
        // calls of known library functions through incompatible types)
        s(g, "{ ")
        foreign_proto(g, ft, "(*volatile w_fp)", false)
        s(g, " = (")
        foreign_proto(g, ft, "", true)
        s(g, ")(w_fnptr)")
        s(g, sym)
        s(g, "; ")
    }
    nres := ir.list_len(m, x.dst)
    rconv := ""
    if nres > 0 && needed(g, ir.list_at(m, x.dst, 0)) {
        r := ir.list_at(m, x.dst, 0)
        reg(g, r)
        s(g, " = ")
        rtt := types.result(tt, ft, 0)
        bk := types.kind(tt, types.base(tt, rtt))
        if bk == .rawptr {
            s(g, "(w_rawptr)")
        } else if ir.class(tt, rtt) == .int_ && ibits(g, rtt) == 64 {
            if isgn(g, rtt) { s(g, "W_OFC_S(") } else { s(g, "W_OFC_U(") }
            rconv = ")"
        }
    }
    if direct { s(g, sym) } else { s(g, "w_fp") }
    s(g, "(")
    for i in 0..ir.list_len(m, x.b) {
        if i > 0 { s(g, ", ") }
        r := ir.list_at(m, x.b, i)
        pt := types.param(tt, ft, i)
        bk := types.kind(tt, types.base(tt, pt))
        if bk == .rawptr {
            s(g, "(void *)")
            op(g, r)
        } else if ir.class(tt, pt) == .int_ && ibits(g, pt) == 64 {
            if isgn(g, pt) { s(g, "W_TOC_S(") } else { s(g, "W_TOC_U(") }
            op(g, r)
            s(g, ")")
        } else {
            op(g, r)
        }
    }
    s(g, ")")
    s(g, rconv)
    if direct { s(g, ";\n") } else { s(g, "; }\n") }
}

ret_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    if g.usesw { s(g, "    w_us = w_us0;\n") }
    n := ir.list_len(m, x.a)
    for i in 1..n {
        s(g, "    *w_o")
        u(g, cast(u64, i + 1))
        s(g, " = ")
        op(g, ir.list_at(m, x.a, i))
        s(g, ";\n")
    }
    if n == 0 {
        s(g, "    return;\n")
        return
    }
    s(g, "    return ")
    op(g, ir.list_at(m, x.a, 0))
    s(g, ";\n")
}

branch :: fn(g: *Gen, x: ir.Ins, k: int) {
    if cast(int, x.b) == k + 1 {
        s(g, "    if (!")
        op(g, x.a)
        s(g, ") goto b")
        u(g, cast(u64, x.c))
        s(g, ";\n")
        return
    }
    s(g, "    if (")
    op(g, x.a)
    s(g, ") goto b")
    u(g, cast(u64, x.b))
    s(g, ";\n")
    if cast(int, x.c) != k + 1 {
        s(g, "    goto b")
        u(g, cast(u64, x.c))
        s(g, ";\n")
    }
}

switch_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    t := rt(g, x.a)
    n := ir.list_len(m, x.b) / 2
    if ibits(g, t) == 64 {
        for i in 0..n {
            s(g, "    if (W_EQ(")
            op(g, x.a)
            s(g, ", ")
            lit(g, t, m.consts.items[cast(int, ir.list_at(m, x.b, 2 * i))])
            s(g, ")) goto b")
            u(g, cast(u64, ir.list_at(m, x.b, 2 * i + 1)))
            s(g, ";\n")
        }
        s(g, "    goto b")
        u(g, cast(u64, x.c))
        s(g, ";\n")
        return
    }
    s(g, "    switch (")
    op(g, x.a)
    s(g, ") {\n")
    for i in 0..n {
        s(g, "    case ")
        lit(g, t, m.consts.items[cast(int, ir.list_at(m, x.b, 2 * i))])
        s(g, ": goto b")
        u(g, cast(u64, ir.list_at(m, x.b, 2 * i + 1)))
        s(g, ";\n")
    }
    s(g, "    default: goto b")
    u(g, cast(u64, x.c))
    s(g, ";\n    }\n")
}

// ---- intrinsics ------------------------------------------------------------------------------

arg_ :: fn(g: *Gen, x: ir.Ins, i: int) -> u32 { return ir.list_at(g.m, x.b, i) }

res_ :: fn(g: *Gen, x: ir.Ins, i: int) -> u32 {
    if i >= ir.list_len(g.m, x.dst) { return 0 }
    return ir.list_at(g.m, x.dst, i)
}

intrinsic :: fn(g: *Gen, x: ir.Ins) {
    k := cast(ir.Intrin, truncate(u8, x.a))
    d := res_(g, x, 0)
    sz := ir.size(g.tt, x.ty)
    kk := site(g, x.site)
    switch k {
    case .offset:
        if !needed(g, d) { return }
        ind(g)
        reg(g, d)
        s(g, " = (w_rawptr)((size_t)")
        op(g, arg_(g, x, 0))
        s(g, " + (size_t)W_PD(")
        op(g, arg_(g, x, 1))
        s(g, "));\n")
    case .diff:
        if !needed(g, d) { return }
        ind(g)
        reg(g, d)
        s(g, " = W_PDS((ptrdiff_t)((size_t)")
        op(g, arg_(g, x, 0))
        s(g, " - (size_t)")
        op(g, arg_(g, x, 1))
        s(g, "));\n")
    case .load:
        if !needed(g, d) || sz == 0 { return }
        s(g, "    memcpy(&")
        reg(g, d)
        s(g, ", ")
        op(g, arg_(g, x, 0))
        s(g, ", ")
        si(g, sz)
        s(g, ");\n")
    case .store:
        if sz == 0 { return }
        v := arg_(g, x, 1)
        tmp := lvbegin(g, v)
        if !tmp { ind(g) }
        s(g, "memcpy(")
        op(g, arg_(g, x, 0))
        s(g, ", &")
        lvop(g, v, tmp)
        s(g, ", ")
        si(g, sz)
        s(g, ");")
        lvend(g, tmp)
        s(g, "\n")
        g.epoch += 1
    case .copy:
        s(g, "    if (!W_ISZ(")
        op(g, arg_(g, x, 2))
        s(g, ")) memmove(")
        op(g, arg_(g, x, 0))
        s(g, ", ")
        op(g, arg_(g, x, 1))
        s(g, ", W_IDX(")
        op(g, arg_(g, x, 2))
        s(g, "));\n")
        g.epoch += 1
    case .fill:
        s(g, "    if (!W_ISZ(")
        op(g, arg_(g, x, 2))
        s(g, ")) memset(")
        op(g, arg_(g, x, 0))
        s(g, ", ")
        op(g, arg_(g, x, 1))
        s(g, ", W_IDX(")
        op(g, arg_(g, x, 2))
        s(g, "));\n")
        g.epoch += 1
    case .init_header:
        s(g, "    { w_u32 w_a = ")
        op(g, arg_(g, x, 1))
        s(g, ", w_b = ")
        op(g, arg_(g, x, 2))
        s(g, "; w_i64 w_c = ")
        op(g, arg_(g, x, 3))
        s(g, "; memcpy(")
        op(g, arg_(g, x, 0))
        s(g, ", &w_a, 4); memcpy(")
        op(g, arg_(g, x, 0))
        s(g, " + 4, &w_b, 4); memcpy(")
        op(g, arg_(g, x, 0))
        s(g, " + 8, &w_c, 8); }\n")
        g.epoch += 1
    case .header_gen, .header_flags, .header_size:
        if !needed(g, d) { return }
        s(g, "    memcpy(&")
        reg(g, d)
        s(g, ", ")
        op(g, arg_(g, x, 0))
        if k == .header_gen { s(g, ", 4);\n") } else if k == .header_flags { s(g, " + 4, 4);\n") } else { s(g, " + 8, 8);\n") }
    case .bump_gen:
        s(g, "    { w_u32 w_g; memcpy(&w_g, ")
        op(g, arg_(g, x, 0))
        s(g, ", 4); if (w_g != W_RETIRED) w_g++; memcpy(")
        op(g, arg_(g, x, 0))
        s(g, ", &w_g, 4);")
        if needed(g, d) {
            s(g, " ")
            reg(g, d)
            s(g, " = w_g != W_RETIRED;")
        }
        s(g, " }\n")
        g.epoch += 1
    case .make_ptr, .make_slice, .make_string:
        if !needed(g, d) { return }
        b := arg_(g, x, 0)
        ind(g)
        reg(g, d)
        s(g, ".addr = ")
        op(g, b)
        s(g, ".addr; memcpy(&")
        reg(g, d)
        s(g, ".gen, ")
        op(g, b)
        s(g, ".header, 4); ")
        reg(g, d)
        s(g, ".hoff = (w_u32)((size_t)")
        op(g, b)
        s(g, ".addr - (size_t)")
        op(g, b)
        s(g, ".header);")
        if k != .make_ptr {
            s(g, " ")
            reg(g, d)
            s(g, ".len = ")
            op_u64(g, arg_(g, x, 1))
            s(g, ";")
        }
        s(g, "\n")
    case .block_of, .slice_block, .string_block:
        p := arg_(g, x, 0)
        if k == .block_of {
            s(g, "    W_CHKGEN(")
            u(g, cast(u64, kk))
            s(g, ", ")
            op(g, p)
            s(g, ");\n")
        } else if k == .slice_block {
            s(g, "    if (!W_ISZ(")
            op(g, p)
            s(g, ".len)) W_CHKGEN(")
            u(g, cast(u64, kk))
            s(g, ", ")
            op(g, p)
            s(g, ");\n")
        }
        if !needed(g, d) { return }
        ind(g)
        reg(g, d)
        s(g, ".addr = ")
        op(g, p)
        s(g, ".addr; ")
        reg(g, d)
        s(g, ".header = (w_rawptr)((size_t)")
        op(g, p)
        s(g, ".addr - ")
        op(g, p)
        s(g, ".hoff); ")
        reg(g, d)
        s(g, ".size = ")
        if k == .block_of {
            lit(g, types.T_I64, cast(u64, sz))
        } else if k == .string_block {
            s(g, "W_U2S(")
            op(g, p)
            s(g, ".len)")
        } else {
            et := types.get(g.tt, types.base(g.tt, rt(g, p))).elem
            s(g, "W_U2S(W_MULW_U(")
            op(g, p)
            s(g, ".len, ")
            lit(g, types.T_U64, cast(u64, ir.size(g.tt, et)))
            s(g, "))")
        }
        s(g, ";\n")
    case .type_name:
        if !needed(g, d) { return }
        ind(g)
        reg(g, d)
        s(g, " = w_type_name(")
        op(g, arg_(g, x, 0))
        s(g, ");\n")
    case .error_name, .error_message:
        if !needed(g, d) { return }
        ind(g)
        reg(g, d)
        s(g, " = w_error_name(")
        op(g, arg_(g, x, 0))
        if k == .error_name { s(g, ", 0);\n") } else { s(g, ", 1);\n") }
    case .utf8_decode:
        sv := arg_(g, x, 0)
        s(g, "    W_CHKGEN(")
        u(g, cast(u64, kk))
        s(g, ", ")
        op(g, sv)
        s(g, ");\n    ")
        if needed(g, d) {
            reg(g, d)
            s(g, " = ")
        }
        s(g, "w_utf8_dec(")
        op(g, sv)
        s(g, ", ")
        op_u64(g, arg_(g, x, 1))
        s(g, ", &")
        reg(g, res_(g, x, 1))
        s(g, ");\n")
    case .fmt_f64:
        ind(g)
        if needed(g, d) {
            reg(g, d)
            s(g, " = ")
        }
        s(g, "w_fmt_f64(")
        op(g, arg_(g, x, 0))
        s(g, ", ")
        op(g, arg_(g, x, 1))
        s(g, ", ")
        u(g, cast(u64, kk))
        s(g, ");\n")
    else:
        s(g, "    w_unreachable(")
        u(g, cast(u64, kk))
        s(g, ");\n")
    }
}
