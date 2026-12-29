// native/func.w: the translation of one IR function into A64 code
// (docs/native-aarch64.md "Code generation").
//
// Every IR register has a home: an allocated machine register (ra.w; only
// integer and float registers) or an 8-byte-aligned stack slot (always for
// aggregates).  Integer values are kept normalised (sign- or zero-extended
// to 64 bits by their type), f32 values in the S view of a V register.
// Instructions are translated one at a time through scratch registers:
// x9-x12 (operands), x16/x17 (addresses; x17 also for large offsets),
// v16-v19 (floats).  Every check is a compare and a branch to a trap stub
// after the function body, which loads the trap's arguments and calls the
// runtime (std/rt), so the success path carries nothing else.

CL_INT : u8 : 0
CL_FLT : u8 : 1
CL_AGG : u8 : 2

// Trap stub kinds.
ST_TRAP   : u8 : 1     // trap(site, a = text, b = len)
ST_REQ    : u8 : 2     // trap_requires(site)
ST_BOUNDS : u8 : 3     // r1 = index, r2 = length, a = signed index
ST_SLICE  : u8 : 4     // r1 = lo, r2 = hi, r3 = length
ST_STRB   : u8 : 5     // r1 = index
ST_STALE  : u8 : 6     // r1 = addr, r2 = gen | hoff << 32
ST_SHIFT  : u8 : 7     // r1 = count, a = signed, b = type text << 32 | len
ST_CAST   : u8 : 8     // r1 = value, a = signed | why << 8, b = type text
ST_FCAST  : u8 : 9     // r1 = v register (f64), a = bits | nan << 8, b = type text
ST_ANY    : u8 : 10    // r1 = have, a = want
ST_STACK  : u8 : 11

// ---- registers -----------------------------------------------------------------------------

rtype :: fn(g: *Gen, r: u32) -> u32 { return g.rty.items[cast(int, r)] }

ibits :: fn(g: *Gen, t: u32) -> int { return ir.int_bits(g.tt, t) }

isgn :: fn(g: *Gen, t: u32) -> bool { return ir.int_signed(g.tt, t) }

is_f32 :: fn(g: *Gen, t: u32) -> bool { return types.kind(g.tt, types.base(g.tt, t)) == .f32 }

fty :: fn(g: *Gen, t: u32) -> u32 {
    if is_f32(g, t) { return 0 }
    return 1
}

tkind :: fn(g: *Gen, t: u32) -> types.Kind { return types.kind(g.tt, types.base(g.tt, t)) }

slot :: fn(g: *Gen, r: u32) -> i64 { return g.rslot.items[cast(int, r)] }

// The value of integer register r in a machine register (sc if loaded).
gpr :: fn(g: *Gen, r: u32, sc: u32) -> u32 {
    ri := cast(int, r)
    if g.rcon.items[ri] != 0 {
        mov_imm(g, sc, g.rbits.items[ri])
        return sc
    }
    if g.rreg.items[ri] != 0 { return g.rreg.items[ri] - 1 }
    ls(g, LDRX, sc, SP, g.rslot.items[ri])
    return sc
}

// The register to compute integer register r into.
gdst :: fn(g: *Gen, r: u32, sc: u32) -> u32 {
    if g.rreg.items[cast(int, r)] != 0 { return g.rreg.items[cast(int, r)] - 1 }
    return sc
}

// Sets integer register r from machine register p.
gset :: fn(g: *Gen, r: u32, p: u32) {
    ri := cast(int, r)
    if g.rreg.items[ri] != 0 {
        q := g.rreg.items[ri] - 1
        if q != p { emit(g, mov(1, q, p)) }
        return
    }
    if g.rslot.items[ri] < 0 { return }
    ls(g, STRX, p, SP, g.rslot.items[ri])
}

// Loads integer register r into machine register p.
gload :: fn(g: *Gen, r: u32, p: u32) {
    q := gpr(g, r, p)
    if q != p { emit(g, mov(1, p, q)) }
}

fpr :: fn(g: *Gen, r: u32, sc: u32) -> u32 {
    ri := cast(int, r)
    if g.rreg.items[ri] != 0 { return g.rreg.items[ri] - 1 }
    if fty(g, rtype(g, r)) == 1 { ls(g, LDRD, sc, SP, g.rslot.items[ri]) } else { ls(g, LDRS, sc, SP, g.rslot.items[ri]) }
    return sc
}

fdst :: fn(g: *Gen, r: u32, sc: u32) -> u32 {
    if g.rreg.items[cast(int, r)] != 0 { return g.rreg.items[cast(int, r)] - 1 }
    return sc
}

fset :: fn(g: *Gen, r: u32, p: u32) {
    ri := cast(int, r)
    ty := fty(g, rtype(g, r))
    if g.rreg.items[ri] != 0 {
        q := g.rreg.items[ri] - 1
        if q != p { emit(g, fmovr(ty, q, p)) }
        return
    }
    if g.rslot.items[ri] < 0 { return }
    if ty == 1 { ls(g, STRD, p, SP, g.rslot.items[ri]) } else { ls(g, STRS, p, SP, g.rslot.items[ri]) }
}

fload :: fn(g: *Gen, r: u32, p: u32) {
    q := fpr(g, r, p)
    if q != p { emit(g, fmovr(fty(g, rtype(g, r)), p, q)) }
}

// ---- immediates, addresses and memory ------------------------------------------------------

// rd = v (64-bit).
mov_imm :: fn(g: *Gen, rd: u32, v: u64) {
    zeros := 0
    ones := 0
    for i in 0..4 {
        h := (v >> cast(u64, 16 * i)) & 0xFFFF
        if h == 0 { zeros += 1 }
        if h == 0xFFFF { ones += 1 }
    }
    if ones > zeros {
        first := true
        for i in 0..4 {
            h := truncate(u32, (v >> cast(u64, 16 * i)) & 0xFFFF)
            if h == 0xFFFF { continue }
            if first {
                emit(g, movn(1, rd, ~h & 0xFFFF, cast(u32, i)))
                first = false
            } else {
                emit(g, movk(1, rd, h, cast(u32, i)))
            }
        }
        if first { emit(g, movn(1, rd, 0, 0)) }
        return
    }
    first := true
    for i in 0..4 {
        h := truncate(u32, (v >> cast(u64, 16 * i)) & 0xFFFF)
        if h == 0 { continue }
        if first {
            emit(g, movz(1, rd, h, cast(u32, i)))
            first = false
        } else {
            emit(g, movk(1, rd, h, cast(u32, i)))
        }
    }
    if first { emit(g, movz(1, rd, 0, 0)) }
}

// A load or store of rt at [base + off] (any offset; large offsets go
// through x17, so base must not be x17).
ls :: fn(g: *Gen, op: u32, rt: u32, base: u32, off: i64) {
    sz := cast(i64, ls_size(op))
    if off >= 0 && off % sz == 0 && off / sz < 4096 {
        emit(g, ldst(op, rt, base, cast(u32, off)))
        return
    }
    if off >= -256 && off < 256 {
        emit(g, ldstu(op, rt, base, off))
        return
    }
    mov_imm(g, IP1, bitcast(u64, off))
    emit(g, ldstr(op, rt, base, IP1))
}

// rd = base + off (base may be SP; rd may be SP).
addr_into :: fn(g: *Gen, rd: u32, base: u32, off: i64) {
    if off == 0 {
        if rd != base {
            if rd == SP || base == SP { emit(g, mov_sp(rd, base)) } else { emit(g, mov(1, rd, base)) }
        }
        return
    }
    if off > 0 && off < 4096 {
        emit(g, addi(1, rd, base, cast(u32, off), 0))
        return
    }
    if off < 0 && off > -4096 {
        emit(g, subi(1, rd, base, cast(u32, -off), 0))
        return
    }
    if off > 0 && off % 4096 == 0 && off < 0x100_0000 {
        emit(g, addi(1, rd, base, cast(u32, off / 4096), 1))
        return
    }
    mov_imm(g, IP1, bitcast(u64, off))
    emit(g, addx(rd, base, IP1))
}

// rd = rn + imm (rn, rd general registers, not SP).
add_imm :: fn(g: *Gen, rd: u32, rn: u32, imm: u64) {
    if imm < 4096 {
        emit(g, addi(1, rd, rn, cast(u32, imm), 0))
        return
    }
    mov_imm(g, IP1, imm)
    emit(g, addr(1, rd, rn, IP1, LSL, 0))
}

// cmp rn, #v (64-bit).
cmp_imm :: fn(g: *Gen, rn: u32, v: u64) {
    if v < 4096 {
        emit(g, cmpi(1, rn, cast(u32, v)))
        return
    }
    if v > 0xFFFF_FFFF_FFFF_F000 {
        emit(g, cmni(1, rn, cast(u32, 0 -% v)))
        return
    }
    mov_imm(g, IP1, v)
    emit(g, cmp(1, rn, IP1))
}

// A pair of X registers at [base + off] (ldp/stp when encodable).
lsp :: fn(g: *Gen, load: bool, r1: u32, r2: u32, base: u32, off: i64) {
    if off % 8 == 0 && off >= -512 && off <= 504 {
        emit(g, ldstp(PAIRX, PAIR_OFF, load, r1, r2, base, off))
        return
    }
    if load {
        ls(g, LDRX, r1, base, off)
        ls(g, LDRX, r2, base, off + 8)
    } else {
        ls(g, STRX, r1, base, off)
        ls(g, STRX, r2, base, off + 8)
    }
}

// Copies n bytes from [sb + so] to [db + do] (bases not x9, x10, x17;
// non-overlapping).
copy :: fn(g: *Gen, db: u32, do: i64, sb: u32, so: i64, n: i64) {
    if n <= 0 { return }
    if n > 256 {
        addr_into(g, 10, sb, so)
        addr_into(g, IP0, db, do)
        emit(g, mov(1, IP1, 10))
        mov_imm(g, 9, cast(u64, n))
        call_word(g, g.w_memmove)
        return
    }
    o: i64 = 0
    while n - o >= 16 {
        lsp(g, true, 9, 10, sb, so + o)
        lsp(g, false, 9, 10, db, do + o)
        o += 16
    }
    if n - o >= 8 {
        ls(g, LDRX, 9, sb, so + o)
        ls(g, STRX, 9, db, do + o)
        o += 8
    }
    if n - o >= 4 {
        ls(g, LDRW, 9, sb, so + o)
        ls(g, STRW, 9, db, do + o)
        o += 4
    }
    if n - o >= 2 {
        ls(g, LDRH, 9, sb, so + o)
        ls(g, STRH, 9, db, do + o)
        o += 2
    }
    if n - o >= 1 {
        ls(g, LDRB, 9, sb, so + o)
        ls(g, STRB, 9, db, do + o)
    }
}

// Zeroes n bytes at [b + off] (b not x9, x10, x16, x17 for large n).
zero_mem :: fn(g: *Gen, b: u32, off: i64, n: i64) {
    if n <= 0 { return }
    if n > 256 {
        addr_into(g, IP0, b, off)
        emit(g, movz(1, 10, 0, 0))
        mov_imm(g, 9, cast(u64, n))
        call_word(g, g.w_memset)
        return
    }
    o: i64 = 0
    while n - o >= 16 {
        lsp(g, false, XZR, XZR, b, off + o)
        o += 16
    }
    if n - o >= 8 {
        ls(g, STRX, XZR, b, off + o)
        o += 8
    }
    if n - o >= 4 {
        ls(g, STRW, XZR, b, off + o)
        o += 4
    }
    if n - o >= 2 {
        ls(g, STRH, XZR, b, off + o)
        o += 2
    }
    if n - o >= 1 { ls(g, STRB, XZR, b, off + o) }
}

st_op :: fn(sz: i64) -> u32 {
    if sz == 1 { return STRB }
    if sz == 2 { return STRH }
    if sz == 4 { return STRW }
    return STRX
}

ld_op :: fn(g: *Gen, t: u32) -> u32 {
    sz := ir.size(g.tt, t)
    sg := isgn(g, t)
    if sz == 1 {
        if sg { return LDRSB }
        return LDRB
    }
    if sz == 2 {
        if sg { return LDRSH }
        return LDRH
    }
    if sz == 4 {
        if sg { return LDRSW }
        return LDRW
    }
    return LDRX
}

// Writes the value of register r to [base + off] (base not x9, x10, x17).
store_vreg :: fn(g: *Gen, r: u32, base: u32, off: i64) {
    ri := cast(int, r)
    sz := g.rsz.items[ri]
    if sz == 0 { return }
    switch g.rcls.items[ri] {
    case CL_INT:
        p := gpr(g, r, 9)
        ls(g, st_op(sz), p, base, off)
    case CL_FLT:
        p := fpr(g, r, 16)
        if sz == 8 { ls(g, STRD, p, base, off) } else { ls(g, STRS, p, base, off) }
    else:
        copy(g, base, off, SP, slot(g, r), sz)
    }
}

// Loads register r from [base + off] (base not x9, x10, x17).
load_vreg :: fn(g: *Gen, r: u32, base: u32, off: i64) {
    ri := cast(int, r)
    sz := g.rsz.items[ri]
    if sz == 0 { return }
    switch g.rcls.items[ri] {
    case CL_INT:
        p := gdst(g, r, 9)
        ls(g, ld_op(g, rtype(g, r)), p, base, off)
        gset(g, r, p)
    case CL_FLT:
        p := fdst(g, r, 16)
        if sz == 8 { ls(g, LDRD, p, base, off) } else { ls(g, LDRS, p, base, off) }
        fset(g, r, p)
    else:
        copy(g, SP, slot(g, r), base, off, sz)
    }
}

// rd = rn normalised to integer type t.
ext :: fn(g: *Gen, rd: u32, rn: u32, t: u32) {
    n := ibits(g, t)
    sg := isgn(g, t)
    if n == 8 {
        if sg { emit(g, sxtb(rd, rn)) } else { emit(g, uxtb(rd, rn)) }
    } else if n == 16 {
        if sg { emit(g, sxth(rd, rn)) } else { emit(g, uxth(rd, rn)) }
    } else if n == 32 {
        if sg { emit(g, sxtw(rd, rn)) } else { emit(g, uxtw(rd, rn)) }
    } else if rd != rn {
        emit(g, mov(1, rd, rn))
    }
}

// The constant bits of an integer of type t, normalised.
norm_bits :: fn(g: *Gen, t: u32, bits: u64) -> u64 {
    n := ibits(g, t)
    if n >= 64 { return bits }
    mask := (cast(u64, 1) << cast(u64, n)) - 1
    v := bits & mask
    if isgn(g, t) && v >> cast(u64, n - 1) != 0 { v |= ~mask }
    return v
}

// The minimum of signed type t (normalised).
min_bits :: fn(g: *Gen, t: u32) -> u64 {
    return ~((cast(u64, 1) << cast(u64, ibits(g, t) - 1)) - 1)
}

// ---- branches and stubs --------------------------------------------------------------------

// A branch to block k (patched when the function is done).
br_block :: fn(g: *Gen, w: u32, k: u32) {
    vec.push(&g.fix, g.a, cast(i64, g.code.n) << 24 | cast(i64, k))
    emit(g, w)
}

// A branch word (b.cond, cbz, b, …) to a new trap stub.
stub :: fn(g: *Gen, w: u32, s: Stub) {
    st := s
    st.at = g.code.n
    vec.push(&g.stubs, g.a, st)
    emit(g, w)
}

// The text of type t's canonical name as (offset << 32 | length).
type_text :: fn(g: *Gen, t: u32) -> u64 {
    nm := types.name(g.tt, t, g.a)
    off := text(g, nm)
    n := len(nm)
    str.free(g.a, nm)
    return cast(u64, off) << 32 | cast(u64, n)
}

msg_text :: fn(g: *Gen, b: []u8) -> (u64, u64) {
    return cast(u64, textb(g, b)), cast(u64, len(b))
}

emit_stubs :: fn(g: *Gen) {
    for i in 0..g.stubs.n {
        s := g.stubs.items[i]
        g.code.items[s.at] = patch_branch(g.code.items[s.at], cast(i64, g.code.n - s.at))
        mov_imm(g, 0, cast(u64, s.site))
        switch s.kind {
        case ST_TRAP:
            mov_imm(g, 1, s.a)
            mov_imm(g, 2, s.b)
            call_rt(g, RT_TRAP)
        case ST_REQ:
            call_rt(g, RT_TRAP_REQ)
        case ST_BOUNDS:
            emit(g, mov(1, 1, s.r1))
            mov_imm(g, 2, s.a)
            if s.r2 == 0xFF { mov_imm(g, 3, s.b) } else { emit(g, mov(1, 3, s.r2)) }
            call_rt(g, RT_TRAP_BOUNDS)
        case ST_SLICE:
            emit(g, mov(1, 1, s.r1))
            emit(g, mov(1, 2, s.r2))
            emit(g, mov(1, 3, s.r3))
            call_rt(g, RT_TRAP_SLICE)
        case ST_STRB:
            emit(g, mov(1, 1, s.r1))
            call_rt(g, RT_TRAP_STRB)
        case ST_STALE:
            emit(g, subr(1, 1, s.r1, s.r2, LSR, 32))
            emit(g, mov(0, 2, s.r2))
            call_rt(g, RT_TRAP_STALE)
        case ST_SHIFT:
            emit(g, mov(1, 1, s.r1))
            mov_imm(g, 2, s.a)
            mov_imm(g, 3, s.b >> 32)
            mov_imm(g, 4, s.b & 0xFFFF_FFFF)
            call_rt(g, RT_TRAP_SHIFT)
        case ST_CAST:
            emit(g, mov(1, 1, s.r1))
            mov_imm(g, 2, s.a & 0xFF)
            mov_imm(g, 3, s.a >> 8)
            mov_imm(g, 4, s.b >> 32)
            mov_imm(g, 5, s.b & 0xFFFF_FFFF)
            call_rt(g, RT_TRAP_CAST)
        case ST_FCAST:
            emit(g, fmovr(1, 0, s.r1))
            mov_imm(g, 1, s.a & 0xFF)
            mov_imm(g, 2, s.a >> 8)
            mov_imm(g, 3, s.b >> 32)
            mov_imm(g, 4, s.b & 0xFFFF_FFFF)
            call_rt(g, RT_TRAP_FCAST)
        case ST_ANY:
            emit(g, mov(1, 1, s.r1))
            mov_imm(g, 2, s.a)
            call_rt(g, RT_TRAP_ANY)
        else:
            call_rt(g, RT_TRAP_STACK)
        }
        emit(g, brk(1))
    }
}

// ---- the calling convention ----------------------------------------------------------------

LK_NONE : u8 : 0
LK_X    : u8 : 1     // n X registers from reg
LK_D    : u8 : 2     // V register reg
LK_STK  : u8 : 3     // on the stack at off (argument area)
LK_XREF : u8 : 4     // address of a copy in X register reg
LK_SREF : u8 : 5     // address of a copy on the stack at off
LK_MEM  : u8 : 6     // result in memory at x8 + off

Loc :: struct {
    kind: u8
    reg:  u32
    n:    u32
    off:  i64
}

Abi :: struct {
    ngr: u32
    nfr: u32
    stk: i64
}

// The location of the next parameter (or result) of type t.
classify :: fn(g: *Gen, t: u32, st: *Abi, result: bool) -> Loc {
    sz := ir.size(g.tt, t)
    c := ir.class(g.tt, t)
    if c == .int_ {
        if st.ngr < 8 {
            st.ngr += 1
            return Loc.{ kind = LK_X, reg = st.ngr - 1, n = 1 }
        }
    } else if c == .float_ {
        if st.nfr < 8 {
            st.nfr += 1
            return Loc.{ kind = LK_D, reg = st.nfr - 1, n = 1 }
        }
    } else {
        if sz == 0 { return Loc.{} }
        if sz <= 24 {
            k := cast(u32, (sz + 7) / 8)
            if st.ngr + k <= 8 {
                st.ngr += k
                return Loc.{ kind = LK_X, reg = st.ngr - k, n = k }
            }
        } else if !result {
            if st.ngr < 8 {
                st.ngr += 1
                return Loc.{ kind = LK_XREF, reg = st.ngr - 1, n = 1 }
            }
            off := st.stk
            st.stk += 8
            return Loc.{ kind = LK_SREF, off = off }
        }
    }
    off := st.stk
    st.stk += (sz + 7) / 8 * 8
    if result { return Loc.{ kind = LK_MEM, off = off } }
    return Loc.{ kind = LK_STK, off = off }
}

// ---- the function --------------------------------------------------------------------------

translate :: fn(g: *Gen, f: u32) {
    m := g.m
    a := g.a
    fu := m.funcs.items[cast(int, f)]
    g.f = f
    g.fu = fu
    nr := fu.nregs + 1
    g.nr = nr
    vec.clear(&g.rty)
    vec.clear(&g.rcls)
    vec.clear(&g.rsz)
    vec.clear(&g.rslot)
    vec.clear(&g.rreg)
    vec.clear(&g.rcon)
    vec.clear(&g.rbits)
    vec.clear(&g.ndef)
    vec.clear(&g.ver)
    vec.clear(&g.rootr)
    vec.clear(&g.rootv)
    vec.clear(&g.chkv)
    vec.clear(&g.chke)
    vec.reserve(&g.rty, a, nr)
    for r in 0..nr {
        t: u32 = 0
        if r > 0 { t = m.regs.items[fu.reg0 + r - 1] }
        vec.push(&g.rty, a, t)
        cl := CL_AGG
        sz: i64 = 0
        if t != 0 {
            c := ir.class(g.tt, t)
            if c == .int_ { cl = CL_INT } else if c == .float_ { cl = CL_FLT }
            sz = ir.size(g.tt, t)
        }
        vec.push(&g.rcls, a, cl)
        vec.push(&g.rsz, a, sz)
        vec.push(&g.rslot, a, -1)
        vec.push(&g.rreg, a, 0)
        vec.push(&g.rcon, a, 0)
        vec.push(&g.rbits, a, 0)
        vec.push(&g.ndef, a, 0)
        vec.push(&g.ver, a, 0)
        vec.push(&g.rootr, a, 0)
        vec.push(&g.rootv, a, 0)
        vec.push(&g.chkv, a, 0)
        vec.push(&g.chke, a, 0)
    }
    vec.clear(&g.bpos)
    for k in 0..fu.nblocks + 1 { vec.push(&g.bpos, a, -1) }
    vec.clear(&g.fix)
    vec.clear(&g.stubs)
    vec.clear(&g.saves)
    g.bchk_blk = -1
    // calls: outgoing argument area and memory results
    g.out_sz = 0
    res_sz: i64 = 0
    has_mem_res := false
    for k in 0..fu.nblocks {
        bl_ := m.blocks.items[fu.block0 + k]
        for j in bl_.first..bl_.first + bl_.n {
            x := m.ins.items[j]
            each_def(g, x)
            if x.op == .call && g.fintr.items[cast(int, x.a)] != 0 { continue }
            if x.op == .call || x.op == .calli {
                st := Abi.{}
                for i in 0..ir.list_len(m, x.b) { _ = classify(g, rtype(g, ir.list_at(m, x.b, i)), &st, false) }
                if slot_type(g, call_type(g, x)) != 0 { _ = slot_arg(&st) }
                if st.stk > g.out_sz { g.out_sz = st.stk }
                st2 := Abi.{}
                for i in 0..call_nres(g, x) { _ = classify(g, rtype(g, ir.list_at(m, x.dst, i)), &st2, true) }
                if st2.stk > res_sz { res_sz = st2.stk }
            }
        }
    }
    if fu.ty != 0 {
        st := Abi.{}
        for i in 0..fu.nres {
            l := classify(g, types.result(g.tt, fu.ty, i), &st, true)
            if l.kind == LK_MEM { has_mem_res = true }
        }
    }
    // constants and register allocation
    find_consts(g)
    ra_allocate(g)
    // the frame: [sp, out_sz) outgoing arguments, then slots, then saves
    o := (g.out_sz + 15) / 16 * 16
    for r in 1..nr {
        if g.rreg.items[r] != 0 || g.rcon.items[r] != 0 { continue }
        if g.rcls.items[r] == CL_AGG && g.rsz.items[r] == 0 { continue }
        if !g.ra.used.items[r] && g.rcls.items[r] != CL_AGG { continue }
        sz := (g.rsz.items[r] + 7) / 8 * 8
        if sz < 8 { sz = 8 }
        if sz >= 16 { o = (o + 15) / 16 * 16 }
        g.rslot.items[r] = o
        o += sz
    }
    o = (o + 15) / 16 * 16
    g.s_scr = o
    o += 32
    g.s_x8 = -1
    if has_mem_res {
        g.s_x8 = o
        o += 16
    }
    g.s_ds = -1
    if slot_type(g, fu.ty) != 0 {
        g.s_ds = o
        o += 16
    }
    g.s_fb = -1
    if fu.flags & ir.IRF_FRAME != 0 {
        g.s_fb = o
        o += 16
    }
    g.s_res = o
    o += (res_sz + 15) / 16 * 16
    g.s_save = o
    o += cast(i64, (g.saves.n + 1) / 2 * 16)
    g.frame = (o + 15) / 16 * 16
    // prologue
    emit(g, ldstp(PAIRX, PAIR_PRE, false, FP, LR, SP, -16))
    emit(g, mov_sp(FP, SP))
    if g.frec.items[cast(int, f)] != 0 || g.frame > 16384 {
        emit(g, mrs_tp(IP0))
        emit(g, ldst(LDRX, IP0, IP0, 0))
        addr_into(g, IP1, SP, -g.frame)
        emit(g, cmp(1, IP1, IP0))
        stub(g, bcond(LO, 0), Stub.{ kind = ST_STACK })
    }
    addr_into(g, SP, SP, -g.frame)
    save_regs(g, false)
    if g.s_x8 >= 0 { ls(g, STRX, 8, SP, g.s_x8) }
    params(g)
    // the body
    g.epoch += 1
    for k in 0..fu.nblocks {
        g.bpos.items[k] = cast(i64, g.code.n)
        g.cur_blk = k
        g.epoch += 1
        bl_ := m.blocks.items[fu.block0 + k]
        j := bl_.first
        while j < bl_.first + bl_.n {
            x := m.ins.items[j]
            if x.op == .refidx || x.op == .refoff {
                n := fold_ref(g, x, j + 1, bl_.first + bl_.n)
                if n > 0 {
                    j += n + 1
                    continue
                }
            }
            if j + 1 < bl_.first + bl_.n && fusable(g, x, m.ins.items[j + 1]) {
                cmp_branch(g, x, m.ins.items[j + 1], k)
                bump_defs(g, x)
                j += 2
                continue
            }
            ins(g, x, k, j)
            j += 1
        }
    }
    for i in 0..g.fix.n {
        fx := g.fix.items[i]
        at := cast(int, fx >> 24)
        k := cast(int, fx & 0xFF_FFFF)
        g.code.items[at] = patch_branch(g.code.items[at], g.bpos.items[k] - cast(i64, at))
    }
    emit_stubs(g)
}

// Stores (load: restores) the callee-saved registers the function uses.
save_regs :: fn(g: *Gen, load: bool) {
    i := 0
    while i < g.saves.n {
        r1 := g.saves.items[i]
        off := g.s_save + cast(i64, i) * 8
        if i + 1 < g.saves.n && (g.saves.items[i + 1] >= 64) == (r1 >= 64) && off <= 504 {
            r2 := g.saves.items[i + 1]
            if r1 >= 64 {
                emit(g, ldstp(PAIRD, PAIR_OFF, load, r1 - 64, r2 - 64, SP, off))
            } else {
                emit(g, ldstp(PAIRX, PAIR_OFF, load, r1, r2, SP, off))
            }
            i += 2
            continue
        }
        if r1 >= 64 {
            if load { ls(g, LDRD, r1 - 64, SP, off) } else { ls(g, STRD, r1 - 64, SP, off) }
        } else {
            if load { ls(g, LDRX, r1, SP, off) } else { ls(g, STRX, r1, SP, off) }
        }
        i += 1
    }
}

// The incoming parameters into their homes.
params :: fn(g: *Gen) {
    if g.s_ds >= 0 {
        // the slot pointer first: the copies below may call the memmove stub
        s0 := Abi.{}
        for r in 1..g.fu.nparams + 1 { _ = classify(g, rtype(g, cast(u32, r)), &s0, false) }
        l := slot_arg(&s0)
        if l.kind == LK_X {
            ls(g, STRX, l.reg, SP, g.s_ds)
        } else {
            ls(g, LDRX, IP0, FP, 16 + l.off)
            ls(g, STRX, IP0, SP, g.s_ds)
        }
    }
    st := Abi.{}
    for r in 1..g.fu.nparams + 1 {
        ru := cast(u32, r)
        l := classify(g, rtype(g, ru), &st, false)
        live := g.ra.used.items[r] || g.rcls.items[r] == CL_AGG
        if !live { continue }
        switch l.kind {
        case LK_X:
            if g.rcls.items[r] == CL_INT {
                gset(g, ru, l.reg)
            } else {
                for k in 0..l.n { ls(g, STRX, l.reg + k, SP, slot(g, ru) + 8 * cast(i64, k)) }
            }
        case LK_D:
            fset(g, ru, l.reg)
        case LK_STK:
            load_vreg(g, ru, FP, 16 + l.off)
        case LK_XREF:
            copy(g, SP, slot(g, ru), l.reg, 0, g.rsz.items[r])
        case LK_SREF:
            ls(g, LDRX, IP0, FP, 16 + l.off)
            copy(g, SP, slot(g, ru), IP0, 0, g.rsz.items[r])
        else:
        }
    }
}

// ---- detail slots (spec §10.5) -------------------------------------------------------------

// The function type a call instruction x calls.
call_type :: fn(g: *Gen, x: ir.Ins) -> u32 {
    if x.op == .call { return g.m.funcs.items[cast(int, x.a)].ty }
    return types.base(g.tt, rtype(g, x.a))
}

// The number of results of call x without its detail register.
call_nres :: fn(g: *Gen, x: ir.Ins) -> int {
    n := ir.list_len(g.m, x.dst)
    if x.flags & ir.IRI_DETAIL != 0 { n -= 1 }
    return n
}

// Functions of type ft take the address of a detail slot (0: none) as a
// trailing integer argument iff their detail type D has a size; returns D
// then, else 0.
slot_type :: fn(g: *Gen, ft: u32) -> u32 {
    if ft == 0 { return 0 }
    d := types.detail(g.tt, ft)
    if d == 0 || ir.size(g.tt, d) == 0 { return 0 }
    return d
}

// The location of the slot pointer argument after the parameters in st.
slot_arg :: fn(st: *Abi) -> Loc {
    if st.ngr < 8 {
        st.ngr += 1
        return Loc.{ kind = LK_X, reg = st.ngr - 1, n = 1 }
    }
    off := st.stk
    st.stk += 8
    return Loc.{ kind = LK_STK, off = off }
}

// The detail slot of call x for the callee: where the detail register's
// value is received (its stack slot, or the scratch area for a value kept
// in a machine register).
detail_home :: fn(g: *Gen, r: u32) -> i64 {
    if g.rcls.items[cast(int, r)] == CL_AGG { return slot(g, r) }
    return g.s_scr
}

// dstore a: stores register a through the incoming slot pointer, if any.
dstore_op :: fn(g: *Gen, x: ir.Ins) {
    if g.s_ds < 0 { return }
    ls(g, LDRX, IP0, SP, g.s_ds)
    at := g.code.n
    emit(g, cbz(1, IP0, 0))
    store_vreg(g, x.a, IP0, 0)
    g.code.items[at] = patch_branch(g.code.items[at], cast(i64, g.code.n - at))
}

// ---- definitions, constants, checked-header tracking ----------------------------------------

each_def :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    switch x.op {
    case .call, .calli, .callf, .intrin:
        for i in 0..ir.list_len(m, x.dst) { g.ndef.items[cast(int, ir.list_at(m, x.dst, i))] += 1 }
    case .addc, .subc, .mulc:
        g.ndef.items[cast(int, x.dst)] += 1
        if x.c != 0 { g.ndef.items[cast(int, x.c)] += 1 }
    case .store, .chkgen, .chkbounds, .chkslice, .chkstrb, .chk, .chktid, .trap, .zone_begin, .zone_end, .count,
         .frame_enter, .frame_exit, .jmp, .br, .switch_, .ret, .unreachable, .nop:
    else:
        if x.dst != 0 { g.ndef.items[cast(int, x.dst)] += 1 }
    }
}

// Block-0 integer constants defined once become immediates (no home).
find_consts :: fn(g: *Gen) {
    m := g.m
    fu := g.fu
    b0 := m.blocks.items[fu.block0]
    for j in b0.first..b0.first + b0.n {
        x := m.ins.items[j]
        if x.op != .const_ && x.op != .zero { continue }
        r := cast(int, x.dst)
        if r == 0 || r <= fu.nparams || g.ndef.items[r] != 1 || g.rcls.items[r] != CL_INT { continue }
        g.rcon.items[r] = 1
        if x.op == .const_ { g.rbits.items[r] = norm_bits(g, g.rty.items[r], m.consts.items[cast(int, x.a)]) }
    }
}

def_ver :: fn(g: *Gen, r: u32) {
    if r == 0 { return }
    g.ver.items[cast(int, r)] += 1
    g.rootr.items[cast(int, r)] = r
    g.rootv.items[cast(int, r)] = g.ver.items[cast(int, r)]
}

bump_defs :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    switch x.op {
    case .call, .calli, .callf, .intrin:
        for i in 0..ir.list_len(m, x.dst) { def_ver(g, ir.list_at(m, x.dst, i)) }
    case .addc, .subc, .mulc:
        def_ver(g, x.dst)
        def_ver(g, x.c)
    case .store, .chkgen, .chkbounds, .chkslice, .chkstrb, .chk, .chktid, .trap, .zone_begin, .zone_end, .count,
         .frame_enter, .frame_exit, .jmp, .br, .switch_, .ret, .unreachable, .nop:
    else:
        def_ver(g, x.dst)
    }
}

root :: fn(g: *Gen, r: u32) -> (u32, u32) {
    if g.rootr.items[cast(int, r)] == 0 { return r, g.ver.items[cast(int, r)] }
    return g.rootr.items[cast(int, r)], g.rootv.items[cast(int, r)]
}

// Has the header of reference register r been checked in this block (no
// call or raw write since)?  Marks it checked.
checked :: fn(g: *Gen, r: u32) -> bool {
    rr, rv := root(g, r)
    ri := cast(int, rr)
    if g.chke.items[ri] == g.epoch && g.chkv.items[ri] == rv + 1 { return true }
    g.chke.items[ri] = g.epoch
    g.chkv.items[ri] = rv + 1
    return false
}

// Was the same bounds check (same index and length registers, unchanged)
// done earlier in this block?  Records it.
bounds_checked :: fn(g: *Gen, x: ir.Ins) -> bool {
    if g.bchk_blk != g.cur_blk {
        g.bchk_blk = g.cur_blk
        vec.clear(&g.bchk)
    }
    va := cast(u64, g.ver.items[cast(int, x.a)])
    vb := cast(u64, g.ver.items[cast(int, x.b)])
    for i in 0..g.bchk.n / 2 {
        if g.bchk.items[2 * i] == (cast(u64, x.a) << 32 | va) && g.bchk.items[2 * i + 1] == (cast(u64, x.b) << 32 | vb) { return true }
    }
    if g.bchk.n >= 32 { vec.clear(&g.bchk) }
    vec.push(&g.bchk, g.a, cast(u64, x.a) << 32 | va)
    vec.push(&g.bchk, g.a, cast(u64, x.b) << 32 | vb)
    return false
}

// ---- instructions --------------------------------------------------------------------------

ins :: fn(g: *Gen, x: ir.Ins, k: int, j: int) {
    m := g.m
    if x.op == .nop { return }
    if (x.op == .const_ || x.op == .zero) && x.dst != 0 && g.rcon.items[cast(int, x.dst)] != 0 {
        bump_defs(g, x)
        return
    }
    derived := x.op == .refoff || x.op == .refidx || x.op == .subslice || x.op == .mov
    rr: u32 = 0
    rv: u32 = 0
    if derived { rr, rv = root(g, x.a) }
    switch x.op {
    case .const_: op_const(g, x)
    case .blob:
        off := blob_off(g, x.a)
        adr_target(g, IP0, TK_RO, 0, off)
        load_vreg(g, x.dst, IP0, 0)
    case .str_: op_str(g, x.dst, x.a, x.b)
    case .zero: op_zero(g, x.dst)
    case .func:
        fnt := x.a
        if fnt == 0 { fnt = g.rtf[RT_POISON_FN] }
        p := gdst(g, x.dst, 9)
        adr_target(g, p, TK_FUNC, fnt, 0)
        gset(g, x.dst, p)
    case .mov: move(g, x.dst, x.a)
    case .add, .sub, .mul: arith(g, x)
    case .div, .rem: divide(g, x)
    case .neg, .abs: unary(g, x)
    case .addw, .subw, .mulw, .and_, .or_, .xor:
        if g.rcls.items[cast(int, x.dst)] == CL_FLT { fminmax(g, x) } else { wrapping(g, x) }
    case .min, .max:
        if g.rcls.items[cast(int, x.dst)] == CL_FLT { fminmax(g, x) } else { iminmax(g, x) }
    case .not:
        pa := gpr(g, x.a, 9)
        emit(g, mvn(1, 11, pa))
        pd := gdst(g, x.dst, 11)
        ext(g, pd, 11, x.ty)
        gset(g, x.dst, pd)
    case .lnot:
        pa := gpr(g, x.a, 9)
        emit(g, cmpi(1, pa, 0))
        pd := gdst(g, x.dst, 11)
        emit(g, cset(pd, EQ))
        gset(g, x.dst, pd)
    case .shl, .shr: shift(g, x)
    case .addc, .subc, .mulc: checked_op(g, x)
    case .eq, .ne, .lt, .le, .gt, .ge: compare(g, x)
    case .cast_: conv(g, x)
    case .trunc:
        pa := gpr(g, x.a, 9)
        pd := gdst(g, x.dst, 9)
        ext(g, pd, pa, x.ty)
        gset(g, x.dst, pd)
    case .bitcast_: bitcast_op(g, x)
    case .extract:
        if g.rcls.items[cast(int, x.a)] == CL_AGG {
            load_vreg(g, x.dst, SP, slot(g, x.a) + cast(i64, x.b))
        } else {
            store_vreg(g, x.a, SP, g.s_scr)
            load_vreg(g, x.dst, SP, g.s_scr + cast(i64, x.b))
        }
    case .insert:
        if g.rcls.items[cast(int, x.dst)] == CL_AGG {
            store_vreg(g, x.a, SP, slot(g, x.dst) + cast(i64, x.b))
        } else {
            store_vreg(g, x.dst, SP, g.s_scr)
            store_vreg(g, x.a, SP, g.s_scr + cast(i64, x.b))
            load_vreg(g, x.dst, SP, g.s_scr)
        }
    case .extracti, .inserti: elem_op(g, x)
    case .chkgen:
        if !checked(g, x.a) { chkgen(g, x.a, x.site) }
    case .load:
        ls(g, LDRX, IP0, SP, slot(g, x.a))
        load_vreg(g, x.dst, IP0, cast(i64, x.b))
    case .store:
        ls(g, LDRX, IP0, SP, slot(g, x.a))
        if x.c == 0 {
            zero_mem(g, IP0, cast(i64, x.b), ir.size(g.tt, x.ty))
        } else {
            store_vreg(g, x.c, IP0, cast(i64, x.b))
        }
    case .refoff: refoff(g, x)
    case .refidx: refidx(g, x)
    case .subslice: subslice(g, x)
    case .frameref:
        lsp(g, true, 9, 10, SP, g.s_fb)
        add_imm(g, 9, 9, cast(u64, x.a))
        if x.a != 0 {
            mov_imm(g, 11, cast(u64, x.a))
            emit(g, addr(1, 10, 10, 11, LSL, 32))
        }
        lsp(g, false, 9, 10, SP, slot(g, x.dst))
    case .mkany:
        copy(g, SP, slot(g, x.dst), SP, slot(g, x.a), 16)
        mov_imm(g, 9, cast(u64, x.b))
        ls(g, STRW, 9, SP, slot(g, x.dst) + 16)
        ls(g, STRW, XZR, SP, slot(g, x.dst) + 20)
    case .chkbounds:
        if bounds_checked(g, x) { return }
        pa := gpr(g, x.a, 9)
        sg: u64 = 0
        if isgn(g, rtype(g, x.a)) { sg = 1 }
        kb, vb := konst(g, x.b)
        if kb && vb < 4096 {
            emit(g, cmpi(1, pa, cast(u32, vb)))
            stub(g, bcond(HS, 0), Stub.{ kind = ST_BOUNDS, site = site(g, x.site), r1 = pa, r2 = 0xFF, a = sg, b = vb })
        } else {
            pb := gpr(g, x.b, 10)
            emit(g, cmp(1, pa, pb))
            stub(g, bcond(HS, 0), Stub.{ kind = ST_BOUNDS, site = site(g, x.site), r1 = pa, r2 = pb, a = sg })
        }
    case .chkslice:
        pa := gpr(g, x.a, 9)
        pb := gpr(g, x.b, 10)
        pc := gpr(g, x.c, 11)
        s := Stub.{ kind = ST_SLICE, site = site(g, x.site), r1 = pa, r2 = pb, r3 = pc }
        emit(g, cmp(1, pa, pb))
        stub(g, bcond(HI, 0), s)
        emit(g, cmp(1, pb, pc))
        stub(g, bcond(HI, 0), s)
    case .chkstrb: chkstrb(g, x)
    case .chk: check_op(g, x)
    case .chktid:
        ls(g, LDRW, 9, SP, slot(g, x.a) + 16)
        cmp_imm(g, 9, cast(u64, x.b))
        stub(g, bcond(NE, 0), Stub.{ kind = ST_ANY, site = site(g, x.site), r1 = 9, a = cast(u64, x.b) })
    case .trap: trap_op(g, x)
    case .call, .calli: call_op(g, x)
    case .callf:
        // rejected by scan (native.foreign)
        emit(g, brk(2))
    case .intrin: intrinsic(g, x)
    case .dstore: dstore_op(g, x)
    case .zone_begin:
        mov_imm(g, 0, cast(u64, x.a))
        mov_imm(g, 1, cast(u64, x.b))
        call_rt(g, RT_ZONE_BEGIN)
    case .zone_end:
        call_rt(g, RT_ZONE_END)
    case .count:
        if x.c == 0 { mov_imm(g, 2, 1) } else { int_to(g, x.c, 2) }
        mov_imm(g, 0, cast(u64, x.a))
        mov_imm(g, 1, cast(u64, x.b))
        call_rt(g, RT_COUNT)
    case .frame_enter:
        mov_imm(g, 0, cast(u64, x.a))
        call_rt(g, RT_FRAME_ENTER)
        ls(g, STRX, 0, SP, g.s_fb)
        ls(g, STRW, 1, SP, g.s_fb + 8)
        ls(g, STRW, 2, SP, g.s_fb + 12)
    case .frame_exit:
        call_rt(g, RT_FRAME_EXIT)
        g.epoch += 1
    case .jmp:
        if cast(int, x.a) != k + 1 { br_block(g, b(0), x.a) }
    case .br: branch(g, x, k)
    case .switch_: switch_op(g, x)
    case .ret: ret_op(g, x)
    case .unreachable:
        mov_imm(g, 0, cast(u64, site(g, x.site)))
        call_rt(g, RT_UNREACHABLE)
        emit(g, brk(1))
    else:
        emit(g, brk(3))
    }
    bump_defs(g, x)
    if derived {
        g.rootr.items[cast(int, x.dst)] = rr
        g.rootv.items[cast(int, x.dst)] = rv
    }
}

// The int register r (as an i64: sign- or zero-extended) into machine register p.
int_to :: fn(g: *Gen, r: u32, p: u32) { gload(g, r, p) }

op_const :: fn(g: *Gen, x: ir.Ins) {
    d := x.dst
    t := rtype(g, d)
    bits := g.m.consts.items[cast(int, x.a)]
    switch g.rcls.items[cast(int, d)] {
    case CL_INT:
        p := gdst(g, d, 9)
        mov_imm(g, p, norm_bits(g, t, bits))
        gset(g, d, p)
    case CL_FLT:
        p := fdst(g, d, 16)
        if is_f32(g, t) {
            mov_imm(g, 9, bits & 0xFFFF_FFFF)
            emit(g, fmov_to_fp(0, p, 9))
        } else {
            mov_imm(g, 9, bits)
            emit(g, fmov_to_fp(1, p, 9))
        }
        fset(g, d, p)
    else:
        mov_imm(g, 9, bits)
        ls(g, STRX, 9, SP, slot(g, d))
    }
}

// A static string reference {addr, gen 0, hoff, len} into register d.
op_str :: fn(g: *Gen, d: u32, off: u32, n: u32) {
    s := slot(g, d)
    if n == 0 {
        zero_mem(g, SP, s, 24)
        return
    }
    adr_target(g, 9, TK_ST, 0, 96 + cast(i64, off))
    mov_imm(g, 10, cast(u64, 16 + off) << 32)
    lsp(g, false, 9, 10, SP, s)
    mov_imm(g, 9, cast(u64, n))
    ls(g, STRX, 9, SP, s + 16)
}

op_zero :: fn(g: *Gen, d: u32) {
    t := rtype(g, d)
    switch g.rcls.items[cast(int, d)] {
    case CL_INT:
        gset(g, d, XZR)
    case CL_FLT:
        p := fdst(g, d, 16)
        emit(g, fmov_to_fp(1, p, XZR))
        fset(g, d, p)
    else:
        sz := g.rsz.items[cast(int, d)]
        if sz == 0 { return }
        if needs_fill(g, t) {
            off := zero_off(g, t)
            adr_target(g, IP0, TK_RO, 0, off)
            copy(g, SP, slot(g, d), IP0, 0, sz)
        } else {
            zero_mem(g, SP, slot(g, d), sz)
        }
    }
}

// dst = a (registers of different classes but the same size go through memory).
move :: fn(g: *Gen, d: u32, a: u32) {
    di := cast(int, d)
    ai := cast(int, a)
    sz := g.rsz.items[di]
    if sz == 0 { return }
    dc := g.rcls.items[di]
    ac := g.rcls.items[ai]
    if dc == CL_INT && ac == CL_INT {
        if g.rcon.items[ai] != 0 {
            pd := gdst(g, d, 9)
            mov_imm(g, pd, norm_bits(g, rtype(g, d), g.rbits.items[ai]))
            gset(g, d, pd)
            return
        }
        p := gpr(g, a, 9)
        pd := gdst(g, d, 9)
        ext(g, pd, p, rtype(g, d))
        gset(g, d, pd)
        return
    }
    if dc == CL_FLT && ac == CL_FLT {
        p := fpr(g, a, 16)
        fset(g, d, p)
        return
    }
    if dc == CL_AGG && ac == CL_AGG {
        n := sz
        if g.rsz.items[ai] < n { n = g.rsz.items[ai] }
        if d != a { copy(g, SP, slot(g, d), SP, slot(g, a), n) }
        return
    }
    if dc == CL_AGG {
        store_vreg(g, a, SP, slot(g, d))
        return
    }
    if ac == CL_AGG {
        load_vreg(g, d, SP, slot(g, a))
        return
    }
    // int <-> float of the same size
    store_vreg(g, a, SP, g.s_scr)
    load_vreg(g, d, SP, g.s_scr)
}

// ---- arithmetic ----------------------------------------------------------------------------

op_name :: fn(op: u8) -> string {
    switch op {
    case ir.OPK_ADD: return "+"
    case ir.OPK_SUB: return "-"
    case ir.OPK_MUL: return "*"
    case ir.OPK_NEG: return "unary -"
    case ir.OPK_ABS: return "abs"
    else: return "?"
    }
}

// The overflow stub of site st for type t.
overflow_stub :: fn(g: *Gen, st: u32, t: u32) -> Stub {
    b: Buf
    defer vec.free(&b, g.a)
    for ch in sbytes("result of ") { vec.push(&b, g.a, ch) }
    for ch in sbytes(op_name(g.m.sites.items[cast(int, st)].op)) { vec.push(&b, g.a, ch) }
    for ch in sbytes(" does not fit in ") { vec.push(&b, g.a, ch) }
    nm := types.name(g.tt, t, g.a)
    for ch in sbytes(nm) { vec.push(&b, g.a, ch) }
    str.free(g.a, nm)
    o, n := msg_text(g, vec.view(&b))
    return Stub.{ kind = ST_TRAP, site = site(g, st), a = o, b = n }
}

text_stub :: fn(g: *Gen, st: u32, t: string) -> Stub {
    return Stub.{ kind = ST_TRAP, site = site(g, st), a = cast(u64, text(g, t)), b = cast(u64, len(t)) }
}

farith :: fn(g: *Gen, x: ir.Ins) {
    ty := fty(g, x.ty)
    fa := fpr(g, x.a, 16)
    fb := fpr(g, x.b, 17)
    fd := fdst(g, x.dst, 18)
    switch x.op {
    case .add: emit(g, fadd(ty, fd, fa, fb))
    case .sub: emit(g, fsub(ty, fd, fa, fb))
    case .mul: emit(g, fmul(ty, fd, fa, fb))
    else: emit(g, fdiv(ty, fd, fa, fb))
    }
    fset(g, x.dst, fd)
}

arith :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if ir.class(g.tt, t) == .float_ {
        farith(g, x)
        return
    }
    pa := gpr(g, x.a, 9)
    n := ibits(g, t)
    sg := isgn(g, t)
    s := overflow_stub(g, x.site, t)
    kb, vb := konst(g, x.b)
    if kb && vb < 4096 && (x.op == .add || x.op == .sub) {
        pd := gdst(g, x.dst, 11)
        if n == 64 {
            if x.op == .add {
                emit(g, addsi(1, pd, pa, cast(u32, vb), 0))
                if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(HS, 0), s) }
            } else {
                emit(g, subsi(1, pd, pa, cast(u32, vb), 0))
                if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(LO, 0), s) }
            }
            gset(g, x.dst, pd)
            return
        }
        if x.op == .add { emit(g, addi(1, 11, pa, cast(u32, vb), 0)) } else { emit(g, subi(1, 11, pa, cast(u32, vb), 0)) }
        ext(g, pd, 11, t)
        emit(g, cmp(1, pd, 11))
        stub(g, bcond(NE, 0), s)
        gset(g, x.dst, pd)
        return
    }
    pb := gpr(g, x.b, 10)
    if n == 64 && (x.op == .add || x.op == .sub) {
        pd := gdst(g, x.dst, 11)
        if x.op == .add {
            emit(g, addsr(1, pd, pa, pb, LSL, 0))
            if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(HS, 0), s) }
        } else {
            emit(g, subsr(1, pd, pa, pb, LSL, 0))
            if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(LO, 0), s) }
        }
        gset(g, x.dst, pd)
        return
    }
    if n == 64 {
        switch x.op {
        case .add:
            emit(g, addsr(1, 11, pa, pb, LSL, 0))
            if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(HS, 0), s) }
        case .sub:
            emit(g, subsr(1, 11, pa, pb, LSL, 0))
            if sg { stub(g, bcond(VS, 0), s) } else { stub(g, bcond(LO, 0), s) }
        else:
            if sg {
                emit(g, mul(1, 11, pa, pb))
                emit(g, smulh(12, pa, pb))
                emit(g, subsr(1, XZR, 12, 11, ASR, 63))
                stub(g, bcond(NE, 0), s)
            } else {
                emit(g, umulh(12, pa, pb))
                stub(g, cbnz(1, 12, 0), s)
                emit(g, mul(1, 11, pa, pb))
            }
        }
    } else {
        switch x.op {
        case .add: emit(g, addr(1, 11, pa, pb, LSL, 0))
        case .sub: emit(g, subr(1, 11, pa, pb, LSL, 0))
        else: emit(g, mul(1, 11, pa, pb))
        }
        ext(g, 12, 11, t)
        emit(g, cmp(1, 12, 11))
        stub(g, bcond(NE, 0), s)
    }
    gset(g, x.dst, 11)
}

divide :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if ir.class(g.tt, t) == .float_ {
        farith(g, x)
        return
    }
    pa := gpr(g, x.a, 9)
    pb := gpr(g, x.b, 10)
    sg := isgn(g, t)
    msg := "division by zero"
    if x.op == .rem { msg = "remainder by zero" }
    stub(g, cbz(1, pb, 0), text_stub(g, x.site, msg))
    if sg {
        b: Buf
        defer vec.free(&b, g.a)
        n := ibits(g, t)
        if n == 64 {
            for ch in sbytes("-9223372036854775808") { vec.push(&b, g.a, ch) }
        } else {
            vec.push(&b, g.a, '-')
            put_dec(&b, g.a, cast(u64, 1) << cast(u64, n - 1))
        }
        if x.op == .div {
            for ch in sbytes(" / -1 does not fit in ") { vec.push(&b, g.a, ch) }
        } else {
            for ch in sbytes(" % -1 does not fit in ") { vec.push(&b, g.a, ch) }
        }
        nm := types.name(g.tt, t, g.a)
        for ch in sbytes(nm) { vec.push(&b, g.a, ch) }
        str.free(g.a, nm)
        o, ln := msg_text(g, vec.view(&b))
        emit(g, cmni(1, pb, 1))
        emit(g, bcond(NE, 4))
        mov_imm(g, IP1, min_bits(g, t))
        emit(g, cmp(1, pa, IP1))
        stub(g, bcond(EQ, 0), Stub.{ kind = ST_TRAP, site = site(g, x.site), a = o, b = ln })
    }
    if sg { emit(g, sdiv(1, 11, pa, pb)) } else { emit(g, udiv(1, 11, pa, pb)) }
    if x.op == .rem { emit(g, msub(1, 11, 11, pb, pa)) }
    gset(g, x.dst, 11)
}

unary :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    if ir.class(g.tt, t) == .float_ {
        ty := fty(g, t)
        fa := fpr(g, x.a, 16)
        fd := fdst(g, x.dst, 17)
        if x.op == .neg { emit(g, fneg(ty, fd, fa)) } else { emit(g, fabs(ty, fd, fa)) }
        fset(g, x.dst, fd)
        return
    }
    pa := gpr(g, x.a, 9)
    s := overflow_stub(g, x.site, t)
    if !isgn(g, t) {
        stub(g, cbnz(1, pa, 0), s)
        gset(g, x.dst, XZR)
        return
    }
    mov_imm(g, IP1, min_bits(g, t))
    emit(g, cmp(1, pa, IP1))
    stub(g, bcond(EQ, 0), s)
    if x.op == .neg {
        emit(g, subr(1, 11, XZR, pa, LSL, 0))
    } else {
        emit(g, cmpi(1, pa, 0))
        emit(g, csneg(1, 11, pa, pa, GE))
    }
    gset(g, x.dst, 11)
}

wrapping :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    pa := gpr(g, x.a, 9)
    kb, vb := konst(g, x.b)
    if kb && vb < 4096 && (x.op == .addw || x.op == .subw) {
        pd := gdst(g, x.dst, 11)
        if x.op == .addw { emit(g, addi(1, pd, pa, cast(u32, vb), 0)) } else { emit(g, subi(1, pd, pa, cast(u32, vb), 0)) }
        ext(g, pd, pd, t)
        gset(g, x.dst, pd)
        return
    }
    pb := gpr(g, x.b, 10)
    pd := gdst(g, x.dst, 11)
    switch x.op {
    case .addw:
        emit(g, addr(1, pd, pa, pb, LSL, 0))
        ext(g, pd, pd, t)
    case .subw:
        emit(g, subr(1, pd, pa, pb, LSL, 0))
        ext(g, pd, pd, t)
    case .mulw:
        emit(g, mul(1, pd, pa, pb))
        ext(g, pd, pd, t)
    case .and_: emit(g, andr(1, pd, pa, pb))
    case .or_: emit(g, orrr(1, pd, pa, pb, LSL, 0))
    else: emit(g, eorr(1, pd, pa, pb))
    }
    gset(g, x.dst, pd)
}

iminmax :: fn(g: *Gen, x: ir.Ins) {
    pa := gpr(g, x.a, 9)
    pb := gpr(g, x.b, 10)
    pd := gdst(g, x.dst, 11)
    emit(g, cmp(1, pa, pb))
    c := LT
    if isgn(g, x.ty) {
        if x.op == .max { c = GT }
    } else {
        c = LO
        if x.op == .max { c = HI }
    }
    emit(g, csel(1, pd, pa, pb, c))
    gset(g, x.dst, pd)
}

// min and max of floats (builtin.minmax.float): a NaN operand is the
// result (a before b); otherwise fmin/fmax (-0.0 below +0.0).
fminmax :: fn(g: *Gen, x: ir.Ins) {
    ty := fty(g, x.ty)
    fa := fpr(g, x.a, 16)
    fb := fpr(g, x.b, 17)
    emit(g, fcmp(ty, fa, fa))
    emit(g, bcond(VS, 5))
    emit(g, fcmp(ty, fb, fb))
    emit(g, bcond(VS, 5))
    if x.op == .min { emit(g, fmin(ty, 18, fa, fb)) } else { emit(g, fmax(ty, 18, fa, fb)) }
    emit(g, b(4))
    emit(g, fmovr(ty, 18, fa))
    emit(g, b(2))
    emit(g, fmovr(ty, 18, fb))
    fset(g, x.dst, 18)
}

shift :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    n := ibits(g, t)
    bt := rtype(g, x.b)
    pa := gpr(g, x.a, 9)
    pb := gpr(g, x.b, 10)
    sg: u64 = 0
    if isgn(g, bt) { sg = 1 }
    emit(g, cmpi(1, pb, cast(u32, n)))
    stub(g, bcond(HS, 0), Stub.{ kind = ST_SHIFT, site = site(g, x.site), r1 = pb, a = sg, b = type_text(g, t) })
    pd := gdst(g, x.dst, 11)
    if x.op == .shl {
        emit(g, lslv(1, pd, pa, pb))
        ext(g, pd, pd, t)
    } else if isgn(g, t) {
        emit(g, asrv(1, pd, pa, pb))
    } else {
        emit(g, lsrv(1, pd, pa, pb))
    }
    gset(g, x.dst, pd)
}

checked_op :: fn(g: *Gen, x: ir.Ins) {
    t := x.ty
    n := ibits(g, t)
    sg := isgn(g, t)
    pa := gpr(g, x.a, 9)
    pb := gpr(g, x.b, 10)
    okc := EQ
    if n == 64 {
        switch x.op {
        case .addc:
            emit(g, addsr(1, 11, pa, pb, LSL, 0))
            if sg { okc = VC } else { okc = LO }
        case .subc:
            emit(g, subsr(1, 11, pa, pb, LSL, 0))
            if sg { okc = VC } else { okc = HS }
        else:
            emit(g, mul(1, 11, pa, pb))
            if sg {
                emit(g, smulh(12, pa, pb))
                emit(g, subsr(1, XZR, 12, 11, ASR, 63))
            } else {
                emit(g, umulh(12, pa, pb))
                emit(g, cmpi(1, 12, 0))
            }
        }
        if x.c != 0 {
            pc := gdst(g, x.c, 12)
            emit(g, cset(pc, okc))
            gset(g, x.c, pc)
        }
        gset(g, x.dst, 11)
        return
    }
    switch x.op {
    case .addc: emit(g, addr(1, 11, pa, pb, LSL, 0))
    case .subc: emit(g, subr(1, 11, pa, pb, LSL, 0))
    else: emit(g, mul(1, 11, pa, pb))
    }
    ext(g, 12, 11, t)
    emit(g, cmp(1, 12, 11))
    if x.c != 0 {
        pc := gdst(g, x.c, 11)
        emit(g, cset(pc, EQ))
        gset(g, x.c, pc)
    }
    gset(g, x.dst, 12)
}

compare :: fn(g: *Gen, x: ir.Ins) {
    if tkind(g, x.ty) == .string {
        str_compare(g, x)
        return
    }
    c := cmp_flags(g, x)
    pd := gdst(g, x.dst, 11)
    emit(g, cset(pd, c))
    gset(g, x.dst, pd)
}

// Can compare x be fused with the branch that follows it?
fusable :: fn(g: *Gen, x: ir.Ins, nx: ir.Ins) -> bool {
    if nx.op != .br || nx.a != x.dst || g.ra.nuse.items[cast(int, x.dst)] != 1 { return false }
    if x.op != .eq && x.op != .ne && x.op != .lt && x.op != .le && x.op != .gt && x.op != .ge { return false }
    return tkind(g, x.ty) != .string
}

// Compare x and branch nx (to nx.b if true, else nx.c) in block k.
cmp_branch :: fn(g: *Gen, x: ir.Ins, nx: ir.Ins, k: int) {
    c := cmp_flags(g, x)
    isf := ir.class(g.tt, x.ty) == .float_
    if cast(int, nx.b) == k + 1 && !isf {
        br_block(g, bcond(invert(c), 0), nx.c)
        return
    }
    if cast(int, nx.b) == k + 1 {
        // floats: the inverse condition is not the negation (NaN)
        emit(g, bcond(c, 2))
        br_block(g, b(0), nx.c)
        return
    }
    br_block(g, bcond(c, 0), nx.b)
    if cast(int, nx.c) != k + 1 { br_block(g, b(0), nx.c) }
}

// The integer register r as an immediate (when it is a constant).
konst :: fn(g: *Gen, r: u32) -> (bool, u64) {
    if g.rcon.items[cast(int, r)] != 0 { return true, g.rbits.items[cast(int, r)] }
    return false, 0
}

// Sets the flags for comparison x; returns the condition that is true when
// x is true.
cmp_flags :: fn(g: *Gen, x: ir.Ins) -> u32 {
    t := x.ty
    k := tkind(g, t)
    if ir.class(g.tt, t) == .float_ {
        ty := fty(g, t)
        fa := fpr(g, x.a, 16)
        fb := fpr(g, x.b, 17)
        emit(g, fcmp(ty, fa, fb))
        switch x.op {
        case .eq: return EQ
        case .ne: return NE
        case .lt: return MI
        case .le: return LS
        case .gt: return GT
        else: return GE
        }
    }
    if k == .ptr || k == .any {
        ls(g, LDRX, 9, SP, slot(g, x.a))
        ls(g, LDRX, 10, SP, slot(g, x.b))
        emit(g, cmp(1, 9, 10))
        if k == .any {
            ls(g, LDRW, 9, SP, slot(g, x.a) + 16)
            ls(g, LDRW, 10, SP, slot(g, x.b) + 16)
            emit(g, bcond(NE, 2))
            emit(g, cmp(0, 9, 10))
        }
        if x.op == .eq { return EQ }
        return NE
    }
    pa := gpr(g, x.a, 9)
    kb, vb := konst(g, x.b)
    if kb && (vb < 4096 || vb > 0xFFFF_FFFF_FFFF_F000) {
        cmp_imm(g, pa, vb)
    } else {
        pb := gpr(g, x.b, 10)
        emit(g, cmp(1, pa, pb))
    }
    sg := ir.class(g.tt, t) == .int_ && isgn(g, t)
    switch x.op {
    case .eq: return EQ
    case .ne: return NE
    case .lt:
        if sg { return LT }
        return LO
    case .le:
        if sg { return LE }
        return LS
    case .gt:
        if sg { return GT }
        return HI
    else:
        if sg { return GE }
        return HS
    }
}

// String ==/!=: equal lengths and (empty or, after generation-checking
// both, equal bytes).
str_compare :: fn(g: *Gen, x: ir.Ins) {
    sa := slot(g, x.a)
    sb := slot(g, x.b)
    ls(g, LDRX, 9, SP, sa + 16)
    ls(g, LDRX, 10, SP, sb + 16)
    emit(g, cmp(1, 9, 10))
    j1 := pos(g)
    emit(g, bcond(NE, 0))           // to false
    j2 := pos(g)
    emit(g, cbz(1, 9, 0))           // to true
    chkgen(g, x.a, x.site)
    chkgen(g, x.b, x.site)
    ls(g, LDRX, 0, SP, sa)
    ls(g, LDRX, 1, SP, sb)
    ls(g, LDRX, 2, SP, sa + 16)
    call_rt(g, RT_STREQ)
    j3 := pos(g)
    emit(g, b(0))                   // to done (x0 = result)
    g.code.items[j2] = patch_branch(g.code.items[j2], cast(i64, pos(g) - j2))
    emit(g, movz(1, 0, 1, 0))
    emit(g, b(2))
    g.code.items[j1] = patch_branch(g.code.items[j1], cast(i64, pos(g) - j1))
    emit(g, movz(1, 0, 0, 0))
    g.code.items[j3] = patch_branch(g.code.items[j3], cast(i64, pos(g) - j3))
    pd := gdst(g, x.dst, 11)
    if x.op == .ne {
        emit(g, cmpi(1, 0, 0))
        emit(g, cset(pd, EQ))
    } else {
        emit(g, mov(1, pd, 0))
    }
    gset(g, x.dst, pd)
}

// ---- conversions ---------------------------------------------------------------------------

int_range :: fn(g: *Gen, t: u32) -> (i64, u64) {
    n := ibits(g, t)
    if isgn(g, t) {
        if n == 64 { return -9223372036854775807 - 1, 0x7FFF_FFFF_FFFF_FFFF }
        return -bitcast(i64, cast(u64, 1) << cast(u64, n - 1)), (cast(u64, 1) << cast(u64, n - 1)) - 1
    }
    if n == 64 { return 0, 0xFFFF_FFFF_FFFF_FFFF }
    return 0, (cast(u64, 1) << cast(u64, n)) - 1
}

is_enum_t :: fn(g: *Gen, t: u32) -> bool { return tkind(g, t) == .enum_t }

is_rune_t :: fn(g: *Gen, t: u32) -> bool { return tkind(g, t) == .rune }

// Is shi > dhi, where shi is the source's maximum (signed or unsigned) and
// dhi the destination's?
above :: fn(shi: u64, dhi: u64) -> bool { return shi > dhi }

conv :: fn(g: *Gen, x: ir.Ins) {
    st := rtype(g, x.a)
    dt := x.ty
    sc := ir.class(g.tt, st)
    dc := ir.class(g.tt, dt)
    if sc == .agg || dc == .agg {
        move(g, x.dst, x.a)
        return
    }
    if sc == .int_ && dc == .float_ {
        p := gpr(g, x.a, 9)
        fd := fdst(g, x.dst, 16)
        if isgn(g, st) { emit(g, scvtf(1, fty(g, dt), fd, p)) } else { emit(g, ucvtf(1, fty(g, dt), fd, p)) }
        fset(g, x.dst, fd)
        return
    }
    if sc == .float_ && dc == .float_ {
        fa := fpr(g, x.a, 16)
        fd := fdst(g, x.dst, 17)
        if is_f32(g, st) == is_f32(g, dt) {
            if fd != fa { emit(g, fmovr(fty(g, dt), fd, fa)) }
        } else if is_f32(g, dt) {
            emit(g, fcvt_ds(fd, fa))
        } else {
            emit(g, fcvt_sd(fd, fa))
        }
        fset(g, x.dst, fd)
        return
    }
    k := site(g, x.site)
    if sc == .float_ {
        fa := fpr(g, x.a, 16)
        if is_f32(g, st) { emit(g, fcvt_sd(17, fa)) } else { emit(g, fmovr(1, 17, fa)) }
        bits: u64 = 64
        if is_f32(g, st) { bits = 32 }
        tt := type_text(g, dt)
        emit(g, fcmp(1, 17, 17))
        stub(g, bcond(VS, 0), Stub.{ kind = ST_FCAST, site = k, r1 = 17, a = bits | 1 << 8, b = tt })
        s := Stub.{ kind = ST_FCAST, site = k, r1 = 17, a = bits, b = tt }
        n := ibits(g, dt)
        sg := isgn(g, dt)
        p2 := 1.0
        e := n
        if sg { e = n - 1 }
        for i in 0..e { p2 *= 2.0 }
        lo := -1.0
        lo_incl := false
        if sg {
            if n == 64 {
                lo = -p2
                lo_incl = true
            } else {
                lo = -p2 - 1.0
            }
        }
        mov_imm(g, 9, bitcast(u64, lo))
        emit(g, fmov_to_fp(1, 18, 9))
        emit(g, fcmp(1, 17, 18))
        if lo_incl { stub(g, bcond(LT, 0), s) } else { stub(g, bcond(LE, 0), s) }
        mov_imm(g, 9, bitcast(u64, p2))
        emit(g, fmov_to_fp(1, 18, 9))
        emit(g, fcmp(1, 17, 18))
        stub(g, bcond(GE, 0), s)
        pd := gdst(g, x.dst, 9)
        if sg { emit(g, fcvtzs(1, 1, pd, 17)) } else { emit(g, fcvtzu(1, 1, pd, 17)) }
        gset(g, x.dst, pd)
        return
    }
    // integer -> integer
    p := gpr(g, x.a, 9)
    if cast_checks(g, st, dt) {
        ssg := isgn(g, st)
        slo, shi := int_range(g, st)
        dlo, dhi := int_range(g, dt)
        tt := type_text(g, dt)
        sgv: u64 = 0
        if ssg { sgv = 1 }
        s := Stub.{ kind = ST_CAST, site = k, r1 = p, a = sgv, b = tt }
        if slo < dlo {
            mov_imm(g, IP1, bitcast(u64, dlo))
            emit(g, cmp(1, p, IP1))
            stub(g, bcond(LT, 0), s)
        }
        if ssg && bitcast(u64, slo) != 0 && cast(u64, 0x7FFF_FFFF_FFFF_FFFF) > dhi && shi > dhi ||
           ssg && shi > dhi || !ssg && shi > dhi {
            mov_imm(g, IP1, dhi)
            emit(g, cmp(1, p, IP1))
            if ssg { stub(g, bcond(GT, 0), s) } else { stub(g, bcond(HI, 0), s) }
        }
        if is_enum_t(g, dt) {
            enum_check(g, dt, p, ssg, Stub.{ kind = ST_CAST, site = k, r1 = p, a = sgv | 1 << 8, b = tt })
        } else if is_rune_t(g, dt) {
            s2 := Stub.{ kind = ST_CAST, site = k, r1 = p, a = sgv | 2 << 8, b = tt }
            mov_imm(g, IP1, 0x10FFFF)
            emit(g, cmp(1, p, IP1))
            if ssg { stub(g, bcond(GT, 0), s2) } else { stub(g, bcond(HI, 0), s2) }
            mov_imm(g, IP1, 0xD800)
            emit(g, cmp(1, p, IP1))
            if ssg { emit(g, bcond(LT, 4)) } else { emit(g, bcond(LO, 4)) }
            mov_imm(g, IP1, 0xDFFF)
            emit(g, cmp(1, p, IP1))
            if ssg { stub(g, bcond(LE, 0), s2) } else { stub(g, bcond(LS, 0), s2) }
        }
    }
    pd := gdst(g, x.dst, 9)
    ext(g, pd, p, dt)
    gset(g, x.dst, pd)
}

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

// Membership of value p (normalised by the source's signedness) in enum dt.
enum_check :: fn(g: *Gen, dt: u32, p: u32, ssg: bool, s: Stub) {
    tt := g.tt
    bt := types.base(tt, dt)
    n := types.count(tt, bt)
    vals: vec.Vec(i64)
    defer vec.free(&vals, g.a)
    for i in 0..n { vec.push(&vals, g.a, bitcast(i64, norm_bits(g, dt, types.member(tt, bt, i).value))) }
    dsg := isgn(g, dt)
    for i in 1..vals.n {
        x := vals.items[i]
        j := i - 1
        while j >= 0 && greater(vals.items[j], x, dsg) {
            vals.items[j + 1] = vals.items[j]
            j -= 1
        }
        vals.items[j + 1] = x
    }
    oks: vec.Vec(int)
    defer vec.free(&oks, g.a)
    i := 0
    while i < vals.n {
        lo := vals.items[i]
        hi := lo
        while i + 1 < vals.n && vals.items[i + 1] == hi + 1 {
            i += 1
            hi = vals.items[i]
        }
        i += 1
        if lo == hi {
            mov_imm(g, IP1, bitcast(u64, lo))
            emit(g, cmp(1, p, IP1))
            vec.push(&oks, g.a, pos(g))
            emit(g, bcond(EQ, 0))
        } else {
            mov_imm(g, IP1, bitcast(u64, lo))
            emit(g, cmp(1, p, IP1))
            skip := pos(g)
            if ssg { emit(g, bcond(LT, 0)) } else { emit(g, bcond(LO, 0)) }
            mov_imm(g, IP1, bitcast(u64, hi))
            emit(g, cmp(1, p, IP1))
            vec.push(&oks, g.a, pos(g))
            if ssg { emit(g, bcond(LE, 0)) } else { emit(g, bcond(LS, 0)) }
            g.code.items[skip] = patch_branch(g.code.items[skip], cast(i64, pos(g) - skip))
        }
    }
    stub(g, b(0), s)
    for w in vec.view(&oks) { g.code.items[w] = patch_branch(g.code.items[w], cast(i64, pos(g) - w)) }
}

greater :: fn(a: i64, b_: i64, sg: bool) -> bool {
    if sg { return a > b_ }
    return bitcast(u64, a) > bitcast(u64, b_)
}

bitcast_op :: fn(g: *Gen, x: ir.Ins) {
    st := rtype(g, x.a)
    dt := x.ty
    sc := g.rcls.items[cast(int, x.a)]
    dc := g.rcls.items[cast(int, x.dst)]
    if sc == CL_FLT && dc == CL_INT {
        fa := fpr(g, x.a, 16)
        pd := gdst(g, x.dst, 9)
        emit(g, fmov_to_gp(fty(g, st), pd, fa))
        ext(g, pd, pd, dt)
        gset(g, x.dst, pd)
        return
    }
    if sc == CL_INT && dc == CL_FLT {
        p := gpr(g, x.a, 9)
        fd := fdst(g, x.dst, 16)
        emit(g, fmov_to_fp(fty(g, dt), fd, p))
        fset(g, x.dst, fd)
        return
    }
    move(g, x.dst, x.a)
}

// ---- aggregates and references -------------------------------------------------------------

// x16 = the address of element (index register b) of the array in a's slot.
elem_addr :: fn(g: *Gen, arr: u32, b_: u32, es: i64) {
    addr_into(g, IP0, SP, slot(g, arr))
    idx := gpr(g, b_, 9)
    scaled(g, IP0, IP0, idx, es)
}

// rd = rn + idx * es (rd, rn not x17; idx not x17).
scaled :: fn(g: *Gen, rd: u32, rn: u32, idx: u32, es: i64) {
    if es == 0 {
        if rd != rn { emit(g, mov(1, rd, rn)) }
        return
    }
    sh := 0
    while sh < 32 && cast(i64, 1) << cast(i64, sh) < es { sh += 1 }
    if cast(i64, 1) << cast(i64, sh) == es {
        emit(g, addr(1, rd, rn, idx, LSL, cast(u32, sh)))
        return
    }
    mov_imm(g, IP1, cast(u64, es))
    emit(g, madd(1, rd, idx, IP1, rn))
}

elem_op :: fn(g: *Gen, x: ir.Ins) {
    arr := x.a
    if x.op == .inserti { arr = x.dst }
    et := types.get(g.tt, types.base(g.tt, rtype(g, arr))).elem
    es := ir.size(g.tt, et)
    if es == 0 { return }
    elem_addr(g, arr, x.b, es)
    if x.op == .extracti { load_vreg(g, x.dst, IP0, 0) } else { store_vreg(g, x.a, IP0, 0) }
}

// The generation check of reference register r (its slot).
chkgen :: fn(g: *Gen, r: u32, st: u32) {
    lsp(g, true, 9, 10, SP, slot(g, r))
    emit(g, subr(1, 11, 9, 10, LSR, 32))
    emit(g, ldst(LDRW, 11, 11, 0))
    emit(g, cmp(0, 11, 10))
    stub(g, bcond(NE, 0), Stub.{ kind = ST_STALE, site = site(g, st), r1 = 9, r2 = 10 })
}

refoff :: fn(g: *Gen, x: ir.Ins) {
    lsp(g, true, 9, 10, SP, slot(g, x.a))
    if x.b != 0 {
        add_imm(g, 9, 9, cast(u64, x.b))
        mov_imm(g, 11, cast(u64, x.b))
        emit(g, addr(1, 10, 10, 11, LSL, 32))
    }
    lsp(g, false, 9, 10, SP, slot(g, x.dst))
    rest_of(g, x.dst, x.a)
}

// The bytes after the reference (len) of a register of the same type.
rest_of :: fn(g: *Gen, d: u32, a: u32) {
    if d == a || rtype(g, d) != rtype(g, a) { return }
    n := g.rsz.items[cast(int, d)]
    if n > 16 { copy(g, SP, slot(g, d) + 16, SP, slot(g, a) + 16, n - 16) }
}

// A reference computed only for the accesses right after it: `refidx` or
// `refoff` R followed by [chkgen R] and one load or store through R, with no
// other read of R.  R is not materialised: the generation check uses the
// base reference (same header and generation) and the access the address
// base + offset.  Returns the number of instructions consumed after x (0:
// not folded).
fold_ref :: fn(g: *Gen, x: ir.Ins, j0: int, jend: int) -> int {
    m := g.m
    r := x.dst
    n := 0
    seen: u32 = 0
    acc := -1
    j := j0
    while j < jend && n < 2 {
        y := m.ins.items[j]
        if y.op == .chkgen && y.a == r && acc < 0 {
            seen += 1
        } else if (y.op == .load || y.op == .store && y.c != r) && y.a == r {
            seen += 1
            acc = j
            n += 1
            break
        } else {
            return 0
        }
        n += 1
        j += 1
    }
    if acc < 0 || seen != g.ra.nuse.items[cast(int, r)] { return 0 }
    // the reference's root is the base's
    rr, rv := root(g, x.a)
    bump_defs(g, x)
    g.rootr.items[cast(int, r)] = rr
    g.rootv.items[cast(int, r)] = rv
    for k in j0..acc {
        if !checked(g, r) { chkgen(g, x.a, m.ins.items[k].site) }
    }
    // x16 = the address
    ls(g, LDRX, IP0, SP, slot(g, x.a))
    if x.op == .refoff {
        add_imm(g, IP0, IP0, cast(u64, x.b))
    } else {
        et := types.get(g.tt, types.base(g.tt, rtype(g, r))).elem
        es := ir.size(g.tt, et)
        if es != 0 {
            idx := gpr(g, x.b, 11)
            scaled(g, IP0, IP0, idx, es)
        }
    }
    y := m.ins.items[acc]
    if y.op == .load {
        load_vreg(g, y.dst, IP0, cast(i64, y.b))
    } else if y.c == 0 {
        zero_mem(g, IP0, cast(i64, y.b), ir.size(g.tt, y.ty))
    } else {
        store_vreg(g, y.c, IP0, cast(i64, y.b))
    }
    bump_defs(g, y)
    return n
}

refidx :: fn(g: *Gen, x: ir.Ins) {
    et := types.get(g.tt, types.base(g.tt, rtype(g, x.dst))).elem
    es := ir.size(g.tt, et)
    idx := gpr(g, x.b, 11)
    lsp(g, true, 9, 10, SP, slot(g, x.a))
    if es != 0 {
        scaled(g, 12, XZR, idx, es)
        emit(g, addr(1, 9, 9, 12, LSL, 0))
        emit(g, addr(1, 10, 10, 12, LSL, 32))
    }
    lsp(g, false, 9, 10, SP, slot(g, x.dst))
    rest_of(g, x.dst, x.a)
}

subslice :: fn(g: *Gen, x: ir.Ins) {
    dt := types.base(g.tt, rtype(g, x.dst))
    es: i64 = 1
    if types.kind(g.tt, dt) != .string { es = ir.size(g.tt, types.get(g.tt, dt).elem) }
    lo := gpr(g, x.b, 11)
    if lo != 11 { emit(g, mov(1, 11, lo)) }
    lsp(g, true, 9, 10, SP, slot(g, x.a))
    if es != 0 {
        scaled(g, 12, XZR, 11, es)
        emit(g, addr(1, 9, 9, 12, LSL, 0))
        emit(g, addr(1, 10, 10, 12, LSL, 32))
    }
    lsp(g, false, 9, 10, SP, slot(g, x.dst))
    hi := gpr(g, x.c, 12)
    emit(g, subr(1, 12, hi, 11, LSL, 0))
    ls(g, STRX, 12, SP, slot(g, x.dst) + 16)
}

chkstrb :: fn(g: *Gen, x: ir.Ins) {
    sa := slot(g, x.a)
    idx := gpr(g, x.b, 12)
    if idx != 12 { emit(g, mov(1, 12, idx)) }
    ls(g, LDRX, 9, SP, sa + 16)
    emit(g, cmp(1, 12, 9))
    j := pos(g)
    emit(g, bcond(HS, 0))
    chkgen(g, x.a, x.site)
    ls(g, LDRX, 9, SP, sa)
    emit(g, ldstr(LDRB, 9, 9, 12))
    emit(g, lsri(0, 9, 9, 6))
    emit(g, cmpi(0, 9, 2))
    stub(g, bcond(EQ, 0), Stub.{ kind = ST_STRB, site = site(g, x.site), r1 = 12 })
    g.code.items[j] = patch_branch(g.code.items[j], cast(i64, pos(g) - j))
}

check_op :: fn(g: *Gen, x: ir.Ins) {
    st := g.m.sites.items[cast(int, x.site)]
    k := site(g, x.site)
    p := gpr(g, x.a, 9)
    if st.kind == .requires_ {
        stub(g, cbz(1, p, 0), Stub.{ kind = ST_REQ, site = k })
        return
    }
    msg := "check failed"
    switch st.kind {
    case .assert_: msg = "assertion failed"
    case .audit_: msg = "audit failed"
    case .ensures_: msg = "postcondition failed"
    case .unwrap: msg = "unwrap of none"
    case .placeholder: msg = "return with _ and an ok error"
    else:
    }
    stub(g, cbz(1, p, 0), text_stub(g, x.site, msg))
}

trap_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    st := m.sites.items[cast(int, x.site)]
    k := site(g, x.site)
    if st.kind == .unsupported || !st.has_fmt {
        msg := ""
        if st.kind == .unsupported { msg = "w1 could not lower this function (a w1 bug)" }
        if st.kind == .assert_ { msg = "assertion failed" } else if st.kind == .audit_ { msg = "audit failed" }
        mov_imm(g, 0, cast(u64, k))
        if msg == "" {
            mov_imm(g, 1, 0)
        } else {
            mov_imm(g, 1, cast(u64, text(g, msg)))
        }
        mov_imm(g, 2, cast(u64, len(msg)))
        call_rt(g, RT_TRAP)
        emit(g, brk(1))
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
    mov_imm(g, 0, cast(u64, k))
    call_rt(g, RT_TRAP_MSG)
    emit(g, brk(1))
}

chunk :: fn(g: *Gen, fmt: u32, i: int, j: int) {
    if j <= i { return }
    mov_imm(g, 0, cast(u64, fmt) + cast(u64, i))
    mov_imm(g, 1, cast(u64, j - i))
    call_rt(g, RT_MB_TEXT)
}

// Formats register r per trap.format.values.
format_arg :: fn(g: *Gen, r: u32) {
    tt := g.tt
    t := rtype(g, r)
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .f64:
        fload(g, r, 0)
        mov_imm(g, 0, 64)
        call_rt(g, RT_MB_FLOAT)
    case .f32:
        p := fpr(g, r, 16)
        emit(g, fcvt_sd(0, p))
        mov_imm(g, 0, 32)
        call_rt(g, RT_MB_FLOAT)
    case .boolean:
        gload(g, r, 0)
        call_rt(g, RT_MB_BOOL)
    case .rune:
        gload(g, r, 0)
        call_rt(g, RT_MB_RUNE)
    case .string:
        s := slot(g, r)
        ls(g, LDRX, 0, SP, s)
        ls(g, LDRX, 1, SP, s + 8)
        ls(g, LDRX, 2, SP, s + 16)
        call_rt(g, RT_MB_STR)
    case .error_val:
        gload(g, r, 0)
        call_rt(g, RT_MB_ERROR)
    case .enum_t:
        p := gpr(g, r, 9)
        dones: vec.Vec(int)
        defer vec.free(&dones, g.a)
        for i in 0..types.count(tt, bt) {
            mb := types.member(tt, bt, i).*
            mov_imm(g, IP1, norm_bits(g, t, mb.value))
            emit(g, cmp(1, p, IP1))
            j := pos(g)
            emit(g, bcond(NE, 0))
            nm := intern.name(g.c.names, mb.name)
            mov_imm(g, 0, cast(u64, text(g, nm)))
            mov_imm(g, 1, cast(u64, len(nm)))
            call_rt(g, RT_MB_TEXT)
            vec.push(&dones, g.a, pos(g))
            emit(g, b(0))
            g.code.items[j] = patch_branch(g.code.items[j], cast(i64, pos(g) - j))
        }
        emit(g, mov(1, 0, p))
        if isgn(g, t) { call_rt(g, RT_MB_INT) } else { call_rt(g, RT_MB_UINT) }
        for w in vec.view(&dones) { g.code.items[w] = patch_branch(g.code.items[w], cast(i64, pos(g) - w)) }
    else:
        if ir.class(tt, t) == .int_ {
            gload(g, r, 0)
            if isgn(g, t) { call_rt(g, RT_MB_INT) } else { call_rt(g, RT_MB_UINT) }
        } else {
            b_: Buf
            defer vec.free(&b_, g.a)
            vec.push(&b_, g.a, '<')
            nm := types.name(tt, t, g.a)
            for ch in sbytes(nm) { vec.push(&b_, g.a, ch) }
            str.free(g.a, nm)
            vec.push(&b_, g.a, '>')
            mov_imm(g, 0, cast(u64, textb(g, vec.view(&b_))))
            mov_imm(g, 1, cast(u64, b_.n))
            call_rt(g, RT_MB_TEXT)
        }
    }
}

// ---- calls ---------------------------------------------------------------------------------

// Records the call ending at the current position (the return address)
// with IR site st.
record_call :: fn(g: *Gen, st: u32) {
    fl: u32 = 0
    if g.fu.flags & ir.IRF_STD == 0 { fl |= CALL_USER }
    if g.frt.items[cast(int, g.f)] != 0 { fl |= CALL_RT }
    vec.push(&g.calls, g.a, cast(u64, g.code.n) << 32 | cast(u64, site(g, st) | fl))
}

call_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    if x.op == .call && g.fintr.items[cast(int, x.a)] != 0 {
        rt_intrinsic(g, x)
        return
    }
    na := ir.list_len(m, x.b)
    sd := slot_type(g, call_type(g, x))
    dr: u32 = 0
    if x.flags & ir.IRI_DETAIL != 0 {
        dr = ir.list_at(m, x.dst, ir.list_len(m, x.dst) - 1)
        if g.rcls.items[cast(int, dr)] == CL_AGG { zero_mem(g, SP, slot(g, dr), g.rsz.items[cast(int, dr)]) }
    }
    // stack arguments first (they may use the memmove stub), then registers
    st := Abi.{}
    for i in 0..na {
        r := ir.list_at(m, x.b, i)
        l := classify(g, rtype(g, r), &st, false)
        if l.kind == LK_STK {
            store_vreg(g, r, SP, l.off)
        } else if l.kind == LK_SREF {
            addr_into(g, 9, SP, slot(g, r))
            ls(g, STRX, 9, SP, l.off)
        }
    }
    st = Abi.{}
    for i in 0..na {
        r := ir.list_at(m, x.b, i)
        l := classify(g, rtype(g, r), &st, false)
        switch l.kind {
        case LK_X:
            if g.rcls.items[cast(int, r)] == CL_INT {
                gload(g, r, l.reg)
            } else {
                for k in 0..l.n { ls(g, LDRX, l.reg + k, SP, slot(g, r) + 8 * cast(i64, k)) }
            }
        case LK_D:
            fload(g, r, l.reg)
        case LK_XREF:
            addr_into(g, l.reg, SP, slot(g, r))
        else:
        }
    }
    if sd != 0 {
        l := slot_arg(&st)
        p := l.reg
        if l.kind != LK_X { p = IP0 }
        if dr != 0 {
            if g.rcls.items[cast(int, dr)] != CL_AGG { ls(g, STRX, XZR, SP, g.s_scr) }
            addr_into(g, p, SP, detail_home(g, dr))
        } else if x.flags & ir.IRI_DFWD != 0 && g.s_ds >= 0 {
            ls(g, LDRX, p, SP, g.s_ds)
        } else {
            emit(g, movz(1, p, 0, 0))
        }
        if l.kind != LK_X { ls(g, STRX, IP0, SP, l.off) }
    }
    nres := call_nres(g, x)
    st2 := Abi.{}
    mem_res := false
    for i in 0..nres {
        l := classify(g, rtype(g, ir.list_at(m, x.dst, i)), &st2, true)
        if l.kind == LK_MEM { mem_res = true }
    }
    if mem_res { addr_into(g, 8, SP, g.s_res) }
    if x.op == .calli {
        gload(g, x.a, IP0)
        emit(g, blr(IP0))
    } else {
        call_func(g, x.a)
    }
    record_call(g, x.site)
    g.epoch += 1
    // results
    st2 = Abi.{}
    for i in 0..nres {
        r := ir.list_at(m, x.dst, i)
        l := classify(g, rtype(g, r), &st2, true)
        if !g.ra.used.items[cast(int, r)] && g.rcls.items[cast(int, r)] != CL_AGG { continue }
        switch l.kind {
        case LK_X:
            if g.rcls.items[cast(int, r)] == CL_INT {
                gset(g, r, l.reg)
            } else {
                for k in 0..l.n { ls(g, STRX, l.reg + k, SP, slot(g, r) + 8 * cast(i64, k)) }
            }
        case LK_D:
            fset(g, r, l.reg)
        case LK_MEM:
            load_vreg(g, r, SP, g.s_res + l.off)
        else:
        }
    }
    if dr != 0 && g.rcls.items[cast(int, dr)] != CL_AGG && g.ra.used.items[cast(int, dr)] {
        load_vreg(g, dr, SP, g.s_scr)
    }
}

ret_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    n := ir.list_len(m, x.a)
    st := Abi.{}
    for i in 0..n {
        r := ir.list_at(m, x.a, i)
        l := classify(g, rtype(g, r), &st, true)
        if l.kind == LK_MEM {
            ls(g, LDRX, IP0, SP, g.s_x8)
            store_vreg(g, r, IP0, l.off)
        }
    }
    st = Abi.{}
    for i in 0..n {
        r := ir.list_at(m, x.a, i)
        l := classify(g, rtype(g, r), &st, true)
        switch l.kind {
        case LK_X:
            if g.rcls.items[cast(int, r)] == CL_INT {
                gload(g, r, l.reg)
            } else {
                for k in 0..l.n { ls(g, LDRX, l.reg + k, SP, slot(g, r) + 8 * cast(i64, k)) }
            }
        case LK_D:
            fload(g, r, l.reg)
        else:
        }
    }
    save_regs(g, true)
    emit(g, mov_sp(SP, FP))
    emit(g, ldstp(PAIRX, PAIR_POST, true, FP, LR, SP, 16))
    emit(g, ret())
}

branch :: fn(g: *Gen, x: ir.Ins, k: int) {
    p := gpr(g, x.a, 9)
    if cast(int, x.b) == k + 1 {
        br_block(g, cbz(1, p, 0), x.c)
        return
    }
    br_block(g, cbnz(1, p, 0), x.b)
    if cast(int, x.c) != k + 1 { br_block(g, b(0), x.c) }
}

switch_op :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    t := rtype(g, x.a)
    p := gpr(g, x.a, 9)
    n := ir.list_len(m, x.b) / 2
    for i in 0..n {
        v := norm_bits(g, t, m.consts.items[cast(int, ir.list_at(m, x.b, 2 * i))])
        cmp_imm(g, p, v)
        br_block(g, bcond(EQ, 0), ir.list_at(m, x.b, 2 * i + 1))
    }
    br_block(g, b(0), x.c)
}

// ---- intrinsics ----------------------------------------------------------------------------

arg_ :: fn(g: *Gen, x: ir.Ins, i: int) -> u32 { return ir.list_at(g.m, x.b, i) }

res_ :: fn(g: *Gen, x: ir.Ins, i: int) -> u32 {
    if i >= ir.list_len(g.m, x.dst) { return 0 }
    return ir.list_at(g.m, x.dst, i)
}

intrinsic :: fn(g: *Gen, x: ir.Ins) {
    k := cast(ir.Intrin, truncate(u8, x.a))
    d := res_(g, x, 0)
    sz := ir.size(g.tt, x.ty)
    switch k {
    case .offset:
        pa := gpr(g, arg_(g, x, 0), 9)
        pb := gpr(g, arg_(g, x, 1), 10)
        pd := gdst(g, d, 11)
        emit(g, addr(1, pd, pa, pb, LSL, 0))
        gset(g, d, pd)
    case .diff:
        pa := gpr(g, arg_(g, x, 0), 9)
        pb := gpr(g, arg_(g, x, 1), 10)
        pd := gdst(g, d, 11)
        emit(g, subr(1, pd, pa, pb, LSL, 0))
        gset(g, d, pd)
    case .load:
        gload(g, arg_(g, x, 0), IP0)
        load_vreg(g, d, IP0, 0)
    case .store:
        gload(g, arg_(g, x, 0), IP0)
        store_vreg(g, arg_(g, x, 1), IP0, 0)
        g.epoch += 1
    case .copy:
        gload(g, arg_(g, x, 1), 10)
        gload(g, arg_(g, x, 2), 11)
        gload(g, arg_(g, x, 0), IP0)
        emit(g, mov(1, IP1, 10))
        emit(g, mov(1, 9, 11))
        call_word(g, g.w_memmove)
        g.epoch += 1
    case .fill:
        gload(g, arg_(g, x, 1), 10)
        gload(g, arg_(g, x, 2), 9)
        gload(g, arg_(g, x, 0), IP0)
        call_word(g, g.w_memset)
        g.epoch += 1
    case .init_header:
        gload(g, arg_(g, x, 0), IP0)
        p1 := gpr(g, arg_(g, x, 1), 9)
        emit(g, ldst(STRW, p1, IP0, 0))
        p2 := gpr(g, arg_(g, x, 2), 9)
        emit(g, ldst(STRW, p2, IP0, 4))
        p3 := gpr(g, arg_(g, x, 3), 9)
        emit(g, ldst(STRX, p3, IP0, 8))
        g.epoch += 1
    case .header_gen, .header_flags, .header_size:
        gload(g, arg_(g, x, 0), IP0)
        pd := gdst(g, d, 9)
        if k == .header_gen {
            emit(g, ldst(LDRW, pd, IP0, 0))
        } else if k == .header_flags {
            emit(g, ldst(LDRW, pd, IP0, 4))
        } else {
            emit(g, ldst(LDRX, pd, IP0, 8))
        }
        gset(g, d, pd)
    case .bump_gen:
        gload(g, arg_(g, x, 0), IP0)
        emit(g, ldst(LDRW, 9, IP0, 0))
        emit(g, addsi(0, 10, 9, 1, 0))
        emit(g, csel(0, 9, 9, 10, HS))
        emit(g, ldst(STRW, 9, IP0, 0))
        g.epoch += 1
        if d != 0 {
            pd := gdst(g, d, 10)
            emit(g, cmni(0, 9, 1))
            emit(g, cset(pd, NE))
            gset(g, d, pd)
        }
    case .make_ptr, .make_slice, .make_string:
        bs := slot(g, arg_(g, x, 0))
        ds := slot(g, d)
        ls(g, LDRX, 9, SP, bs)
        ls(g, LDRX, 10, SP, bs + 8)
        emit(g, ldst(LDRW, 11, 10, 0))
        emit(g, subr(1, 10, 9, 10, LSL, 0))
        emit(g, orrr(1, 11, 11, 10, LSL, 32))
        lsp(g, false, 9, 11, SP, ds)
        if k != .make_ptr {
            p := gpr(g, arg_(g, x, 1), 9)
            ls(g, STRX, p, SP, ds + 16)
        }
    case .block_of, .slice_block, .string_block:
        p := arg_(g, x, 0)
        ps := slot(g, p)
        if k == .block_of {
            if !checked(g, p) { chkgen(g, p, x.site) }
        } else if k == .slice_block {
            ls(g, LDRX, 9, SP, ps + 16)
            j := pos(g)
            emit(g, cbz(1, 9, 0))
            chkgen(g, p, x.site)
            g.code.items[j] = patch_branch(g.code.items[j], cast(i64, pos(g) - j))
        }
        if d == 0 { return }
        ds := slot(g, d)
        lsp(g, true, 9, 10, SP, ps)
        emit(g, subr(1, 10, 9, 10, LSR, 32))
        lsp(g, false, 9, 10, SP, ds)
        if k == .block_of {
            mov_imm(g, 9, cast(u64, sz))
        } else if k == .string_block {
            ls(g, LDRX, 9, SP, ps + 16)
        } else {
            et := types.get(g.tt, types.base(g.tt, rtype(g, p))).elem
            ls(g, LDRX, 9, SP, ps + 16)
            mov_imm(g, 10, cast(u64, ir.size(g.tt, et)))
            emit(g, mul(1, 9, 9, 10))
        }
        ls(g, STRX, 9, SP, ds + 16)
    case .type_name, .error_name, .error_message:
        gload(g, arg_(g, x, 0), 0)
        if k == .type_name { call_rt(g, RT_TYPE_NAME) } else if k == .error_name { call_rt(g, RT_ERROR_NAME) } else { call_rt(g, RT_ERROR_MSG) }
        g.epoch += 1
        if d != 0 {
            ds := slot(g, d)
            lsp(g, false, 0, 1, SP, ds)
            ls(g, STRX, 2, SP, ds + 16)
        }
    case .utf8_decode:
        sv := arg_(g, x, 0)
        if !checked(g, sv) { chkgen(g, sv, x.site) }
        gload(g, arg_(g, x, 1), 2)
        ls(g, LDRX, 0, SP, slot(g, sv))
        ls(g, LDRX, 1, SP, slot(g, sv) + 16)
        call_rt(g, RT_UTF8_DECODE)
        g.epoch += 1
        if d != 0 { gset(g, d, 0) }
        d2 := res_(g, x, 1)
        if d2 != 0 { gset(g, d2, 1) }
    case .fmt_f64:
        bv := arg_(g, x, 0)
        bs := slot(g, bv)
        ls(g, LDRX, 9, SP, bs + 16)
        j := pos(g)
        emit(g, cbz(1, 9, 0))
        chkgen(g, bv, x.site)
        g.code.items[j] = patch_branch(g.code.items[j], cast(i64, pos(g) - j))
        fload(g, arg_(g, x, 1), 0)
        ls(g, LDRX, 0, SP, bs)
        ls(g, LDRX, 1, SP, bs + 16)
        mov_imm(g, 2, cast(u64, site(g, x.site)))
        call_rt(g, RT_FMT_F64)
        g.epoch += 1
        if d != 0 { gset(g, d, 0) }
    else:
        emit(g, brk(4))
    }
}

// Calls of the std/rt intrinsics (native.w IN_*), compiled inline.
rt_intrinsic :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    k := g.fintr.items[cast(int, x.a)]
    d := res_(g, x, 0)
    switch k {
    case IN_SYSCALL:
        for i in 1..ir.list_len(m, x.b) { gload(g, arg_(g, x, i), cast(u32, i - 1)) }
        gload(g, arg_(g, x, 0), 8)
        emit(g, svc0())
        if d != 0 { gset(g, d, 0) }
    case IN_TP:
        pd := gdst(g, d, 9)
        emit(g, mrs_tp(pd))
        gset(g, d, pd)
    case IN_SET_TP:
        p := gpr(g, arg_(g, x, 0), 9)
        emit(g, msr_tp(p))
    case IN_FP:
        gset(g, d, FP)
    case IN_INFO:
        pd := gdst(g, d, 9)
        rel(g, RK_ADR, TK_INFO, 0, 0)
        emit(g, adrp(pd, 0))
        emit(g, addi(1, pd, pd, 0, 0))
        gset(g, d, pd)
    case IN_CTX_SAVE:
        // buf: [0] sp, [8] fp, [16] resume, [24..104) x19-x28, [104..168) d8-d15
        gload(g, arg_(g, x, 0), IP0)
        emit(g, mov_sp(IP1, SP))
        emit(g, ldst(STRX, IP1, IP0, 0))
        emit(g, ldst(STRX, FP, IP0, 8))
        at := pos(g)
        emit(g, adr(IP1, 0))
        emit(g, ldst(STRX, IP1, IP0, 16))
        for i in 0..5 {
            r := cast(u32, 19 + 2 * i)
            emit(g, ldstp(PAIRX, PAIR_OFF, false, r, r + 1, IP0, 24 + 16 * cast(i64, i)))
        }
        for i in 0..4 {
            r := cast(u32, 8 + 2 * i)
            emit(g, ldstp(PAIRD, PAIR_OFF, false, r, r + 1, IP0, 104 + 16 * cast(i64, i)))
        }
        emit(g, movz(1, 0, 0, 0))
        g.code.items[at] = adr(IP1, cast(i64, pos(g) - at) * 4)
        g.epoch += 1
        if d != 0 { gset(g, d, 0) }
    case IN_CTX_RESTORE:
        gload(g, arg_(g, x, 1), 0)
        gload(g, arg_(g, x, 0), IP0)
        for i in 0..5 {
            r := cast(u32, 19 + 2 * i)
            emit(g, ldstp(PAIRX, PAIR_OFF, true, r, r + 1, IP0, 24 + 16 * cast(i64, i)))
        }
        for i in 0..4 {
            r := cast(u32, 8 + 2 * i)
            emit(g, ldstp(PAIRD, PAIR_OFF, true, r, r + 1, IP0, 104 + 16 * cast(i64, i)))
        }
        emit(g, ldst(LDRX, FP, IP0, 8))
        emit(g, ldst(LDRX, IP1, IP0, 0))
        emit(g, mov_sp(SP, IP1))
        emit(g, ldst(LDRX, IP1, IP0, 16))
        emit(g, br(IP1))
    else:
        emit(g, brk(5))
    }
}
