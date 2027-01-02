// ir/opt.w: what the code generators share about single instructions
// (the registers they read and write, which ones are pure, the integer
// helpers of constants and casts) and the IR cleanup run on every function
// before a backend translates it (docs/ir.md §9.1).

// ---- operands -----------------------------------------------------------------------------

// The roles of an op (`roles`): which fields of its instructions are
// registers it reads (R_*) or writes (W_*), and whether it is pure: without
// effects and traps, its only output its results (P_PURE), or pure
// depending on its types (P_TYPED, see `pure`).  A field that is 0 names
// no register.
pub R_A     : u16 : 1
pub R_B     : u16 : 2
pub R_C     : u16 : 4
pub R_DST   : u16 : 8       // insert, inserti: the aggregate they update
pub R_LA    : u16 : 16      // the registers of the operand list a (trap, ret)
pub R_LB    : u16 : 32      // the registers of the operand list b (the arguments of calls and intrinsics)
pub W_DST   : u16 : 64
pub W_C     : u16 : 128     // addc, subc, mulc: the overflow flag
pub W_LDST  : u16 : 256     // the registers of the list dst (the results of calls and intrinsics)
pub P_PURE  : u16 : 512
pub P_TYPED : u16 : 1024

pub roles :: fn(op: Op) -> u16 {
    switch op {
    case .const_, .blob, .str_, .zero, .func, .frameref:
        return W_DST | P_PURE
    case .frame_enter, .frame_exit, .jmp, .unreachable, .nop, .trace_enter, .trace_release:
        return 0
    case .trace_ret, .trace_exit, .trace_release_ok:
        return R_A
    case .mov, .not, .lnot, .trunc, .bitcast_, .extract, .load, .refoff, .mkany:
        return R_A | W_DST | P_PURE
    case .neg, .abs, .cast_:
        return R_A | W_DST | P_TYPED
    case .chkgen, .chk, .chktid, .br, .switch_, .dstore:
        return R_A
    case .insert:
        return R_A | R_DST | W_DST | P_PURE
    case .inserti:
        return R_A | R_B | R_DST | W_DST | P_PURE
    case .store:
        return R_A | R_C
    case .subslice:
        return R_A | R_B | R_C | W_DST | P_PURE
    case .chkslice:
        return R_A | R_B | R_C
    case .trap, .ret:
        return R_LA
    case .call, .callf:
        return R_LB | W_LDST
    case .intrin:
        return R_LB | W_LDST | P_TYPED
    case .calli:
        return R_A | R_LB | W_LDST
    case .addc, .subc, .mulc:
        return R_A | R_B | W_DST | W_C
    case .chkbounds, .chkstrb:
        return R_A | R_B
    case .addw, .subw, .mulw, .and_, .or_, .xor, .min, .max, .extracti, .refidx:
        return R_A | R_B | W_DST | P_PURE
    case .add, .sub, .mul, .div, .rem, .eq, .ne, .lt, .le, .gt, .ge:
        return R_A | R_B | W_DST | P_TYPED
    else:
        // shl, shr
        return R_A | R_B | W_DST
    }
}

// The registers instruction x reads, into o (cleared first).
pub uses :: fn(m: *Module, x: Ins, o: *vec.Vec(u32)) {
    a := m.a
    vec.clear(o)
    k := roles(x.op)
    if k & R_A != 0 && x.a != 0 { vec.push(o, a, x.a) }
    if k & R_B != 0 && x.b != 0 { vec.push(o, a, x.b) }
    if k & R_C != 0 && x.c != 0 { vec.push(o, a, x.c) }
    if k & R_DST != 0 && x.dst != 0 { vec.push(o, a, x.dst) }
    if k & R_LA != 0 { list_regs(m, x.a, o) }
    if k & R_LB != 0 { list_regs(m, x.b, o) }
}

// The registers instruction x writes, into o (cleared first).
pub defs :: fn(m: *Module, x: Ins, o: *vec.Vec(u32)) {
    vec.clear(o)
    k := roles(x.op)
    if k & W_DST != 0 && x.dst != 0 { vec.push(o, m.a, x.dst) }
    if k & W_C != 0 && x.c != 0 { vec.push(o, m.a, x.c) }
    if k & W_LDST != 0 { list_regs(m, x.dst, o) }
}

// Appends the registers (not 0) of operand list l to o.
list_regs :: fn(m: *Module, l: u32, o: *vec.Vec(u32)) {
    for i in 0..list_len(m, l) {
        r := list_at(m, l, i)
        if r != 0 { vec.push(o, m.a, r) }
    }
}

// Is instruction x of function f pure (P_PURE)?  The arithmetic of
// floats, comparisons other than of strings, unchecked casts and the
// intrinsics that only read are.
pure :: fn(m: *Module, f: u32, x: Ins) -> bool {
    k := roles(x.op)
    if k & P_PURE != 0 { return true }
    if k & P_TYPED == 0 { return false }
    tt := m.tt
    switch x.op {
    case .eq, .ne, .lt, .le, .gt, .ge:
        return types.kind(tt, types.base(tt, x.ty)) != .string
    case .add, .sub, .mul, .div, .rem, .neg, .abs:
        return class(tt, x.ty) == .float_
    case .cast_:
        return !cast_checks(tt, reg_type(m, f, x.a), x.ty)
    case .intrin:
        switch cast(Intrin, truncate(u8, x.a)) {
        case .offset, .diff, .load, .header_gen, .header_flags, .header_size, .make_ptr, .make_slice,
             .make_string, .type_name, .error_name, .error_message, .static_key, .prof_now, .tp, .fp, .info:
            return true
        else:
            return false
        }
    else:
        return false
    }
}

// ---- integers -----------------------------------------------------------------------------

// The bits of an integer constant of type t, zero- or sign-extended to 64.
pub norm_bits :: fn(tt: *types.Table, t: u32, bits: u64) -> u64 {
    n := int_bits(tt, t)
    if n >= 64 { return bits }
    mask := (cast(u64, 1) << cast(u64, n)) - 1
    v := bits & mask
    if int_signed(tt, t) && v >> cast(u64, n - 1) != 0 { v |= ~mask }
    return v
}

// A run of consecutive enum values, lo..=hi (i64 bits: ordered as signed
// or unsigned by the enum's type).
pub Range :: struct {
    pub lo: i64
    pub hi: i64
}

// The values of enum type dt (normalised by norm_bits) as ascending runs of
// consecutive values: what a cast to dt checks. The caller frees the result.
pub enum_ranges :: fn(tt: *types.Table, dt: u32, a: *Allocator) -> vec.Vec(Range) {
    bt := types.base(tt, dt)
    n := types.count(tt, bt)
    vals := vec.make(i64, a, n)
    defer vec.free_slice(a, vals)
    for i in 0..n { vals[i] = bitcast(i64, norm_bits(tt, dt, types.member(tt, bt, i).value)) }
    if int_signed(tt, dt) {
        sort.sort(vals, fn(x: i64, y: i64) -> bool { return x < y })
    } else {
        sort.sort(vals, fn(x: i64, y: i64) -> bool { return bitcast(u64, x) < bitcast(u64, y) })
    }
    rs: vec.Vec(Range)
    i := 0
    while i < n {
        r := Range.{ lo = vals[i], hi = vals[i] }
        while i + 1 < n && vals[i + 1] == r.hi + 1 {
            i += 1
            r.hi = vals[i]
        }
        i += 1
        vec.push(&rs, a, r)
    }
    return rs
}

// The value range of integer type t as (min, max) in i64/u64 bits: for
// unsigned types min = 0.
pub int_range :: fn(tt: *types.Table, t: u32) -> (i64, u64) {
    n := int_bits(tt, t)
    if int_signed(tt, t) {
        if n == 64 { return -9223372036854775807 - 1, 0x7FFF_FFFF_FFFF_FFFF }
        return -bitcast(i64, cast(u64, 1) << cast(u64, n - 1)), (cast(u64, 1) << cast(u64, n - 1)) - 1
    }
    if n == 64 { return 0, 0xFFFF_FFFF_FFFF_FFFF }
    return 0, (cast(u64, 1) << cast(u64, n)) - 1
}

// Does cast(dt, value of type st) need a check?
pub cast_checks :: fn(tt: *types.Table, st: u32, dt: u32) -> bool {
    sc := class(tt, st)
    dc := class(tt, dt)
    if sc == .agg || dc == .agg { return false }
    if sc == .float_ { return dc == .int_ }
    if dc == .float_ { return false }
    k := types.kind(tt, types.base(tt, dt))
    if k == .enum_t || k == .rune { return true }
    slo, shi := int_range(tt, st)
    dlo, dhi := int_range(tt, dt)
    return slo < dlo || shi > dhi
}

// ---- zero values --------------------------------------------------------------------------

// Is the zero value of type t not all zero bytes (it contains a none-len
// niche optional)?
pub needs_fill :: fn(tt: *types.Table, t: u32) -> bool {
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .opt: return types.niche(tt, bt) == 2
    case .struct_t:
        for i in 0..types.count(tt, bt) {
            if needs_fill(tt, types.field(tt, bt, i).ty) { return true }
        }
        return false
    case .array: return types.get(tt, bt).len > 0 && needs_fill(tt, types.get(tt, bt).elem)
    else: return false
    }
}

// The offsets (from `at`) of the 8-byte all-ones words of the zero value
// of type t, into o: every other byte is zero.
pub zero_ones :: fn(tt: *types.Table, t: u32, at: i64, o: *vec.Vec(i64), a: *Allocator) {
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .opt:
        if types.niche(tt, bt) == 2 { vec.push(o, a, at + 16) }
    case .struct_t:
        for i in 0..types.count(tt, bt) {
            fd := types.field(tt, bt, i).*
            zero_ones(tt, fd.ty, at + fd.off, o, a)
        }
    case .array:
        et := types.get(tt, bt).elem
        es := size(tt, et)
        n := types.get(tt, bt).len
        if n > 0 && needs_fill(tt, et) {
            for i in 0..n { zero_ones(tt, et, at + i * es, o, a) }
        }
    else:
    }
}

// Writes the zero value of type t into b, which holds zero bytes: the
// all-ones words of zero_ones.
pub fill_zero :: fn(tt: *types.Table, t: u32, b: []u8, a: *Allocator) {
    if !needs_fill(tt, t) { return }
    ones: vec.Vec(i64)
    defer vec.free(&ones, a)
    zero_ones(tt, t, 0, &ones, a)
    for o in vec.view(&ones) {
        for i in 0..8 { b[cast(int, o) + i] = 0xFF }
    }
}

// ---- the cleanup pass ---------------------------------------------------------------------

// What `clean` knows of one register.
Reg :: struct {
    cst:   bool     // its only definition so far is a block-0 integer constant
    ver:   u32      // definition version
    rootr: u32      // the register whose header it shares (0: itself)
    rootv: u32      // and that register's version
    chkv:  u32      // version + 1 checked in epoch chke
    chke:  u32
    dead:  int      // its pure definitions found dead so far: the last one (index + 1, 0: none), chained by Cleaner.next
    cbits: u64      // the constant's value (norm_bits)
}

// Scratch of `clean`, reused across functions, and what it leaves for the
// code generators.
pub Cleaner :: struct {
    // per register of the module, at index reg0 + r (r >= 1) for register
    // r of a cleaned function: the definitions and the reads of its
    // remaining instructions
    pub ndef: vec.Vec(u32)
    pub nuse: vec.Vec(u32)
    nd:    []u32            // the function's part of ndef and nuse (index r)
    nu:    []u32
    r:     vec.Vec(Reg)     // per register of the function
    keep:  vec.Vec(bool)    // per instruction of the function: live
    next:  vec.Vec(int)     // per instruction: the previous dead definition of its result (index + 1, 0: none)
    bchk:  vec.Vec(u64)     // bounds checks of this block: (a << 32 | version) pairs
    cand:  vec.Vec(int)     // bounds checks of constants (removed if the constants are defined once)
    work:  vec.Vec(int)     // revived instructions (drain)
    ops:   vec.Vec(u32)
    epoch: u32
}

pub cleaner_release :: fn(c: *Cleaner, a: *Allocator) {
    vec.free(&c.ndef, a)
    vec.free(&c.nuse, a)
    vec.free(&c.r, a)
    vec.free(&c.keep, a)
    vec.free(&c.next, a)
    vec.free(&c.bchk, a)
    vec.free(&c.cand, a)
    vec.free(&c.work, a)
    vec.free(&c.ops, a)
}

// Cleans IR function f in place (docs/ir.md §9.1) in one forward and one
// backward pass over its instructions:
// 1. forward: checks dominated by an equal earlier check in the same block
//    are removed (spec opt.check.dominated): a `chkgen` of a header
//    checked since the last call or raw memory write (references derived
//    by refoff/refidx/subslice/mov share their root's header), a
//    `chkbounds` of unchanged registers checked before, or of block-0
//    integer constants defined once that pass (decided at the end of the
//    pass, when the definitions are counted); the generation check of
//    block_of and utf8_decode is marked IRI_CHECKED;
// 2. backward: pure instructions whose results no remaining instruction
//    reads are removed.  A register first read after its pure definitions
//    were passed over (in a loop) revives them (Reg.dead), so one pass
//    removes what iterating to a fixed point would;
// 3. each block is compacted in place (no nop remains in it; the
//    instructions after its end are not part of it), and the definitions
//    and reads of each register are left in c.ndef and c.nuse.
pub clean :: fn(c: *Cleaner, m: *Module, f: u32) {
    a := m.a
    fu := m.funcs.items[cast(int, f)]
    first := m.blocks.items[fu.block0].first
    last := m.blocks.items[fu.block0 + fu.nblocks - 1]
    end := last.first + last.n
    zero(c, a, fu.reg0, fu.nregs + 1, end - first)
    rs := c.r.items
    nd := c.nd
    // 1. dominated checks
    vec.clear(&c.cand)
    for k in 0..fu.nblocks {
        c.epoch += 1
        vec.clear(&c.bchk)
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            x := m.ins.items[j]
            switch x.op {
            case .chkgen:
                if checked(c, rs, x.a) { m.ins.items[j] = Ins.{} }
                continue
            case .chkbounds:
                if bounds_seen(c, rs, a, x) {
                    m.ins.items[j] = Ins.{}
                } else if rs[cast(int, x.a)].cst && rs[cast(int, x.b)].cst &&
                          rs[cast(int, x.a)].cbits < rs[cast(int, x.b)].cbits {
                    vec.push(&c.cand, a, j)
                }
                continue
            case .refoff, .refidx, .subslice, .mov:
                // derived references share their root's header
                if x.dst == 0 { continue }
                rr, rv := root(rs, x.a)
                g := &rs[cast(int, x.dst)]
                nd[cast(int, x.dst)] += 1
                g.cst = false
                g.ver += 1
                g.rootr = rr
                g.rootv = rv
                continue
            case .const_, .zero:
                if x.dst == 0 { continue }
                g := &rs[cast(int, x.dst)]
                nd[cast(int, x.dst)] += 1
                g.ver += 1
                g.rootr = 0
                g.cst = false
                if k == 0 && nd[cast(int, x.dst)] == 1 && cast(int, x.dst) > fu.nparams {
                    t := m.regs.items[fu.reg0 + cast(int, x.dst) - 1]
                    g.cst = class(m.tt, t) == .int_
                    if g.cst && x.op == .const_ { g.cbits = norm_bits(m.tt, t, m.consts.items[cast(int, x.a)]) }
                }
                continue
            case .call, .calli, .callf, .frame_exit:
                c.epoch += 1
            case .intrin:
                switch cast(Intrin, truncate(u8, x.a)) {
                case .block_of:
                    if checked(c, rs, list_at(m, x.b, 0)) { m.ins.items[j].flags |= IRI_CHECKED }
                case .utf8_decode:
                    if checked(c, rs, list_at(m, x.b, 0)) { m.ins.items[j].flags |= IRI_CHECKED }
                    c.epoch += 1
                case .store, .copy, .fill, .bump_gen, .type_name, .error_name, .error_message,
                     .syscall, .set_tp, .ctx_save, .ctx_restore:
                    c.epoch += 1
                else:
                }
            else:
            }
            // a new version of each register x writes
            k2 := roles(x.op)
            if k2 & (W_C | W_LDST) != 0 {
                defs(m, x, &c.ops)
                for r in vec.view(&c.ops) { redef(c, r) }
            } else if k2 & W_DST != 0 && x.dst != 0 {
                g := &rs[cast(int, x.dst)]
                nd[cast(int, x.dst)] += 1
                g.cst = false
                g.ver += 1
                g.rootr = 0
            }
        }
    }
    for j in vec.view(&c.cand) {
        x := m.ins.items[j]
        if nd[cast(int, x.a)] == 1 && nd[cast(int, x.b)] == 1 { m.ins.items[j] = Ins.{} }
    }
    // 2. registers read by live instructions, backwards
    keep := c.keep.items
    nu := c.nu
    lo := end       // the first instruction not kept (or revived)
    j := end - 1
    while j >= first {
        x := m.ins.items[j]
        i := j - first
        j -= 1
        k := roles(x.op)
        live := x.op != .nop
        if k & P_PURE != 0 || k & P_TYPED != 0 && pure(m, f, x) {
            d := x.dst
            if x.op == .intrin { d = result(m, x) }
            if d == 0 || nu[cast(int, d)] == 0 {
                // dead (so far)
                live = false
                count_defs(c, m, x, true)
                if d != 0 {
                    c.next.items[i] = rs[cast(int, d)].dead
                    rs[cast(int, d)].dead = i + 1
                }
            }
        }
        keep[i] = live
        if !live {
            lo = first + i
            continue
        }
        if k & (R_LA | R_LB) != 0 {
            reads(c, m, x)
            if c.work.n > 0 { drain(c, m, first) }
            continue
        }
        if k & R_A != 0 && x.a != 0 {
            nu[cast(int, x.a)] += 1
            if rs[cast(int, x.a)].dead != 0 { revive(c, a, x.a) }
        }
        if k & R_B != 0 && x.b != 0 {
            nu[cast(int, x.b)] += 1
            if rs[cast(int, x.b)].dead != 0 { revive(c, a, x.b) }
        }
        if k & R_C != 0 && x.c != 0 {
            nu[cast(int, x.c)] += 1
            if rs[cast(int, x.c)].dead != 0 { revive(c, a, x.c) }
        }
        if k & R_DST != 0 && x.dst != 0 {
            nu[cast(int, x.dst)] += 1
            if rs[cast(int, x.dst)].dead != 0 { revive(c, a, x.dst) }
        }
        if c.work.n > 0 { drain(c, m, first) }
    }
    // 3. each block is compacted in place: its nops move to its end, past
    // its new length (instructions before lo stay)
    for k in 0..fu.nblocks {
        bl := &m.blocks.items[fu.block0 + k]
        e := bl.first + bl.n
        if e <= lo { continue }
        w := bl.first
        for j2 in bl.first..e {
            if !keep[j2 - first] { continue }
            if w != j2 { m.ins.items[w] = m.ins.items[j2] }
            w += 1
        }
        for j2 in w..e { m.ins.items[j2] = Ins.{} }
        bl.n = w - bl.first
    }
}

// Zeroes the scratch of a function with nr - 1 registers from reg0 and n
// instructions (keep and next are written before they are read).
zero :: fn(c: *Cleaner, a: *Allocator, reg0: int, nr: int, n: int) {
    vec.reserve(&c.ndef, a, reg0 + nr)
    vec.reserve(&c.nuse, a, reg0 + nr)
    if c.ndef.n < reg0 + nr {
        c.ndef.n = reg0 + nr
        c.nuse.n = reg0 + nr
    }
    c.nd = c.ndef.items[reg0..reg0 + nr]
    c.nu = c.nuse.items[reg0..reg0 + nr]
    nd := c.nd
    nu := c.nu
    for i in 1..nr {
        nd[i] = 0
        nu[i] = 0
    }
    vec.reserve(&c.r, a, nr)
    c.r.n = nr
    rs := c.r.items
    for i in 0..nr { rs[i] = Reg.{} }
    vec.reserve(&c.keep, a, n)
    vec.reserve(&c.next, a, n)
    c.keep.n = n
    c.next.n = n
}

// A new definition of register r.
redef :: fn(c: *Cleaner, r: u32) {
    g := &c.r.items[cast(int, r)]
    c.nd[cast(int, r)] += 1
    g.cst = false
    g.ver += 1
    g.rootr = 0
}

// Removes (dead) or restores the definitions of x from the counts.
count_defs :: fn(c: *Cleaner, m: *Module, x: Ins, dead: bool) {
    k := roles(x.op)
    if k & (W_C | W_LDST) != 0 {
        defs(m, x, &c.ops)
        for r in vec.view(&c.ops) {
            if dead { c.nd[cast(int, r)] -= 1 } else { c.nd[cast(int, r)] += 1 }
        }
    } else if k & W_DST != 0 && x.dst != 0 {
        if dead { c.nd[cast(int, x.dst)] -= 1 } else { c.nd[cast(int, x.dst)] += 1 }
    }
}

// Counts the reads of instruction x.
reads :: fn(c: *Cleaner, m: *Module, x: Ins) {
    uses(m, x, &c.ops)
    for i in 0..c.ops.n {
        r := c.ops.items[i]
        c.nu[cast(int, r)] += 1
        if c.r.items[cast(int, r)].dead != 0 { revive(c, m.a, r) }
    }
}

// Register r is read for the first time: queues its pure definitions
// found dead (work).
revive :: fn(c: *Cleaner, a: *Allocator, r: u32) {
    d := c.r.items[cast(int, r)].dead
    c.r.items[cast(int, r)].dead = 0
    while d != 0 {
        vec.push(&c.work, a, d - 1)
        d = c.next.items[d - 1]
    }
}

// Keeps the queued instructions, and counts their definitions and reads.
drain :: fn(c: *Cleaner, m: *Module, first: int) {
    while c.work.n > 0 {
        i := vec.pop(&c.work)
        y := m.ins.items[first + i]
        c.keep.items[i] = true
        count_defs(c, m, y, false)
        reads(c, m, y)
    }
}

// The result of pure instruction x (0: none).
result :: fn(m: *Module, x: Ins) -> u32 {
    if x.op != .intrin { return x.dst }
    if list_len(m, x.dst) == 0 { return 0 }
    return list_at(m, x.dst, 0)
}

root :: fn(rs: []Reg, r: u32) -> (u32, u32) {
    g := rs[cast(int, r)]
    if g.rootr == 0 { return r, g.ver }
    return g.rootr, g.rootv
}

// Has the header of reference register r been checked in this block (no
// call or raw write since)?  Marks it checked.
checked :: fn(c: *Cleaner, rs: []Reg, r: u32) -> bool {
    rr, rv := root(rs, r)
    g := &rs[cast(int, rr)]
    if g.chke == c.epoch && g.chkv == rv + 1 { return true }
    g.chke = c.epoch
    g.chkv = rv + 1
    return false
}

// Was the same bounds check (same index and length registers, unchanged)
// done earlier in this block?  Records it (at most 16 per block).
bounds_seen :: fn(c: *Cleaner, rs: []Reg, a: *Allocator, x: Ins) -> bool {
    ka := cast(u64, x.a) << 32 | cast(u64, rs[cast(int, x.a)].ver)
    kb := cast(u64, x.b) << 32 | cast(u64, rs[cast(int, x.b)].ver)
    for i in 0..c.bchk.n / 2 {
        if c.bchk.items[2 * i] == ka && c.bchk.items[2 * i + 1] == kb { return true }
    }
    if c.bchk.n >= 32 { vec.clear(&c.bchk) }
    vec.push(&c.bchk, a, ka)
    vec.push(&c.bchk, a, kb)
    return false
}
