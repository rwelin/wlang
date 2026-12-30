// ir/opt.w: what the code generators share about single instructions
// (the registers they read and write, which ones are pure, the integer
// helpers of constants and casts) and the IR cleanup run on every function
// before a backend translates it (docs/ir.md §9.1).

// ---- operands -----------------------------------------------------------------------------

// The registers instruction x reads, into o (cleared first).
pub uses :: fn(m: *Module, x: Ins, o: *vec.Vec(u32)) {
    a := m.a
    vec.clear(o)
    switch x.op {
    case .const_, .blob, .str_, .zero, .func, .frameref, .zone_begin, .zone_end, .frame_enter, .frame_exit,
         .jmp, .unreachable, .nop:
    case .mov, .neg, .abs, .not, .lnot, .cast_, .trunc, .bitcast_, .extract, .chkgen, .load, .refoff, .mkany,
         .chk, .chktid, .br, .switch_, .dstore:
        vec.push(o, a, x.a)
    case .insert:
        vec.push(o, a, x.a)
        vec.push(o, a, x.dst)
    case .inserti:
        vec.push(o, a, x.a)
        vec.push(o, a, x.b)
        vec.push(o, a, x.dst)
    case .store:
        vec.push(o, a, x.a)
        if x.c != 0 { vec.push(o, a, x.c) }
    case .subslice, .chkslice:
        vec.push(o, a, x.a)
        vec.push(o, a, x.b)
        vec.push(o, a, x.c)
    case .count:
        if x.c != 0 { vec.push(o, a, x.c) }
    case .trap, .ret:
        for i in 0..list_len(m, x.a) { vec.push(o, a, list_at(m, x.a, i)) }
    case .call, .intrin, .callf:
        for i in 0..list_len(m, x.b) { vec.push(o, a, list_at(m, x.b, i)) }
    case .calli:
        vec.push(o, a, x.a)
        for i in 0..list_len(m, x.b) { vec.push(o, a, list_at(m, x.b, i)) }
    else:
        // binary operators, comparisons, checked arithmetic, extracti,
        // refidx, chkbounds, chkstrb
        vec.push(o, a, x.a)
        vec.push(o, a, x.b)
    }
}

// The registers instruction x writes, into o (cleared first).
pub defs :: fn(m: *Module, x: Ins, o: *vec.Vec(u32)) {
    a := m.a
    vec.clear(o)
    switch x.op {
    case .call, .calli, .callf, .intrin:
        for i in 0..list_len(m, x.dst) {
            r := list_at(m, x.dst, i)
            if r != 0 { vec.push(o, a, r) }
        }
    case .addc, .subc, .mulc:
        vec.push(o, a, x.dst)
        if x.c != 0 { vec.push(o, a, x.c) }
    case .store, .chkgen, .chkbounds, .chkslice, .chkstrb, .chk, .chktid, .trap, .zone_begin, .zone_end, .count,
         .frame_enter, .frame_exit, .jmp, .br, .switch_, .ret, .unreachable, .nop, .dstore:
    else:
        if x.dst != 0 { vec.push(o, a, x.dst) }
    }
}

// Is instruction x of function f without effects and traps, its only
// output its results (dst, or the result of a pure intrinsic)?
pure :: fn(m: *Module, f: u32, x: Ins) -> bool {
    tt := m.tt
    switch x.op {
    case .const_, .blob, .str_, .zero, .func, .mov, .addw, .subw, .mulw, .and_, .or_, .xor, .not, .lnot,
         .min, .max, .extract, .insert, .extracti, .inserti, .load, .refoff, .refidx, .subslice, .frameref,
         .mkany, .trunc, .bitcast_:
        return true
    case .eq, .ne, .lt, .le, .gt, .ge:
        return types.kind(tt, types.base(tt, x.ty)) != .string
    case .add, .sub, .mul, .div, .rem, .neg, .abs:
        return class(tt, x.ty) == .float_
    case .cast_:
        return !cast_checks(tt, reg_type(m, f, x.a), x.ty)
    case .intrin:
        switch cast(Intrin, truncate(u8, x.a)) {
        case .offset, .diff, .load, .header_gen, .header_flags, .header_size, .make_ptr, .make_slice,
             .make_string, .type_name, .error_name, .error_message, .tp, .fp, .info:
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
    case .opt: return opt_niche(tt, bt) == 2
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
        if opt_niche(tt, bt) == 2 { vec.push(o, a, at + 16) }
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

// ---- the cleanup pass ---------------------------------------------------------------------

// What `clean` knows of one register.
Reg :: struct {
    need:  bool     // read by a live instruction
    cst:   bool     // a block-0 integer constant defined once
    ndef:  u32      // definitions
    dead:  u32      // the pass in which its pure definition was found dead
    ver:   u32      // definition version
    rootr: u32      // the register whose header it shares (0: itself)
    rootv: u32      // and that register's version
    chkv:  u32      // version + 1 checked in epoch chke
    chke:  u32
    cbits: u64      // the constant's value (norm_bits)
}

// Scratch of `clean`, reused across functions.
pub Cleaner :: struct {
    r:     vec.Vec(Reg)     // per register
    keep:  vec.Vec(bool)    // per instruction of the function: live in the last pass
    bchk:  vec.Vec(u64)     // bounds checks of this block: (a << 32 | version) pairs
    ops:   vec.Vec(u32)
    epoch: u32
    pass:  u32
}

pub cleaner_release :: fn(c: *Cleaner, a: *Allocator) {
    vec.free(&c.r, a)
    vec.free(&c.keep, a)
    vec.free(&c.bchk, a)
    vec.free(&c.ops, a)
}

// Cleans IR function f in place (docs/ir.md §9.1):
// 1. checks dominated by an equal earlier check in the same block are
//    removed (spec opt.check.dominated): a `chkgen` of a header checked
//    since the last call or raw memory write (references derived by
//    refoff/refidx/subslice/mov share their root's header), a
//    `chkbounds` of unchanged registers checked before, or of constants
//    that pass; the generation check of block_of and utf8_decode is marked
//    IRI_CHECKED;
// 2. pure instructions whose results no remaining instruction reads are
//    removed;
// 3. the blocks are compacted (no nop remains).
pub clean :: fn(c: *Cleaner, m: *Module, f: u32) {
    a := m.a
    fu := m.funcs.items[cast(int, f)]
    vec.clear(&c.r)
    for i in 0..fu.nregs + 1 { vec.push(&c.r, a, Reg.{}) }
    rs := c.r.items
    first := m.blocks.items[fu.block0].first
    last := m.blocks.items[fu.block0 + fu.nblocks - 1]
    end := last.first + last.n
    // block-0 integer constants defined once
    for j in first..end {
        defs(m, m.ins.items[j], &c.ops)
        for r in vec.view(&c.ops) { rs[cast(int, r)].ndef += 1 }
    }
    b0 := m.blocks.items[fu.block0]
    for j in b0.first..b0.first + b0.n {
        x := m.ins.items[j]
        if x.op != .const_ && x.op != .zero { continue }
        r := cast(int, x.dst)
        if r == 0 || r <= fu.nparams || rs[r].ndef != 1 { continue }
        t := reg_type(m, f, x.dst)
        if class(m.tt, t) != .int_ { continue }
        rs[r].cst = true
        if x.op == .const_ { rs[r].cbits = norm_bits(m.tt, t, m.consts.items[cast(int, x.a)]) }
    }
    // 1. dominated checks
    for k in 0..fu.nblocks {
        c.epoch += 1
        vec.clear(&c.bchk)
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            x := &m.ins.items[j]
            derived := x.op == .refoff || x.op == .refidx || x.op == .subslice || x.op == .mov
            rr: u32 = 0
            rv: u32 = 0
            if derived { rr, rv = root(rs, x.a) }
            switch x.op {
            case .chkgen:
                if checked(c, rs, x.a) { x.* = Ins.{} }
            case .chkbounds:
                ra := rs[cast(int, x.a)]
                rb := rs[cast(int, x.b)]
                if ra.cst && rb.cst && ra.cbits < rb.cbits || bounds_seen(c, rs, a, x.*) { x.* = Ins.{} }
            case .call, .calli, .callf, .frame_exit:
                c.epoch += 1
            case .intrin:
                switch cast(Intrin, truncate(u8, x.a)) {
                case .block_of:
                    if checked(c, rs, list_at(m, x.b, 0)) { x.flags |= IRI_CHECKED }
                case .utf8_decode:
                    if checked(c, rs, list_at(m, x.b, 0)) { x.flags |= IRI_CHECKED }
                    c.epoch += 1
                case .store, .copy, .fill, .init_header, .bump_gen, .type_name, .error_name, .error_message,
                     .syscall, .set_tp, .ctx_save, .ctx_restore:
                    c.epoch += 1
                else:
                }
            else:
            }
            defs(m, x.*, &c.ops)
            for r in vec.view(&c.ops) {
                rs[cast(int, r)].ver += 1
                rs[cast(int, r)].rootr = 0
            }
            // derived references share their root's header
            if derived && x.dst != 0 {
                rs[cast(int, x.dst)].rootr = rr
                rs[cast(int, x.dst)].rootv = rv
            }
        }
    }
    // 2. registers read by live instructions, backwards to a fixed point:
    // another pass is needed only when a register becomes needed after
    // its pure definition was passed over as dead in this pass
    vec.clear(&c.keep)
    for j in first..end { vec.push(&c.keep, a, false) }
    changed := true
    while changed {
        changed = false
        c.pass += 1
        j := end - 1
        while j >= first {
            x := m.ins.items[j]
            keep := x.op != .nop
            if keep && pure(m, f, x) {
                d := result(m, x)
                keep = d != 0 && rs[cast(int, d)].need
                if !keep && d != 0 { rs[cast(int, d)].dead = c.pass }
            }
            c.keep.items[j - first] = keep
            if keep {
                uses(m, x, &c.ops)
                for r in vec.view(&c.ops) {
                    if r != 0 && !rs[cast(int, r)].need {
                        rs[cast(int, r)].need = true
                        if rs[cast(int, r)].dead == c.pass { changed = true }
                    }
                }
            }
            j -= 1
        }
    }
    // 3. compaction
    w := first
    for k in 0..fu.nblocks {
        bl := &m.blocks.items[fu.block0 + k]
        bf := w
        for j in bl.first..bl.first + bl.n {
            if !c.keep.items[j - first] { continue }
            m.ins.items[w] = m.ins.items[j]
            w += 1
        }
        bl.first = bf
        bl.n = w - bf
    }
    for j in w..end { m.ins.items[j] = Ins.{} }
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
