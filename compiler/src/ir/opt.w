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
             .make_string, .type_name, .error_name, .error_message:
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

// Scratch of `clean`, reused across functions.
pub Cleaner :: struct {
    need:  vec.Vec(u8)      // per register: read by a live instruction
    ndef:  vec.Vec(u32)     // per register: definitions
    cst:   vec.Vec(u8)      // per register: a block-0 integer constant defined once
    cbits: vec.Vec(u64)     // its value (norm_bits)
    ver:   vec.Vec(u32)     // per register: definition version
    rootr: vec.Vec(u32)     // per register: the register whose header it shares (0: itself)
    rootv: vec.Vec(u32)     // and that register's version
    chkv:  vec.Vec(u32)     // per register: version + 1 checked in epoch chke
    chke:  vec.Vec(u32)
    epoch: u32
    bchk:  vec.Vec(u64)     // bounds checks of this block: (a << 32 | version) pairs
    ops:   vec.Vec(u32)
}

pub cleaner_release :: fn(c: *Cleaner, a: *Allocator) {
    vec.free(&c.need, a)
    vec.free(&c.ndef, a)
    vec.free(&c.cst, a)
    vec.free(&c.cbits, a)
    vec.free(&c.ver, a)
    vec.free(&c.rootr, a)
    vec.free(&c.rootv, a)
    vec.free(&c.chkv, a)
    vec.free(&c.chke, a)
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
    nr := fu.nregs + 1
    vec.clear(&c.need)
    vec.clear(&c.ndef)
    vec.clear(&c.cst)
    vec.clear(&c.cbits)
    vec.clear(&c.ver)
    vec.clear(&c.rootr)
    vec.clear(&c.rootv)
    vec.clear(&c.chkv)
    vec.clear(&c.chke)
    for i in 0..nr {
        vec.push(&c.need, a, 0)
        vec.push(&c.ndef, a, 0)
        vec.push(&c.cst, a, 0)
        vec.push(&c.cbits, a, 0)
        vec.push(&c.ver, a, 0)
        vec.push(&c.rootr, a, 0)
        vec.push(&c.rootv, a, 0)
        vec.push(&c.chkv, a, 0)
        vec.push(&c.chke, a, 0)
    }
    // block-0 integer constants defined once
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            defs(m, m.ins.items[j], &c.ops)
            for r in vec.view(&c.ops) { c.ndef.items[cast(int, r)] += 1 }
        }
    }
    b0 := m.blocks.items[fu.block0]
    for j in b0.first..b0.first + b0.n {
        x := m.ins.items[j]
        if x.op != .const_ && x.op != .zero { continue }
        r := cast(int, x.dst)
        if r == 0 || r <= fu.nparams || c.ndef.items[r] != 1 { continue }
        t := reg_type(m, f, x.dst)
        if class(m.tt, t) != .int_ { continue }
        c.cst.items[r] = 1
        if x.op == .const_ { c.cbits.items[r] = norm_bits(m.tt, t, m.consts.items[cast(int, x.a)]) }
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
            if derived { rr, rv = root(c, x.a) }
            switch x.op {
            case .chkgen:
                if checked(c, x.a) { x.* = Ins.{} }
            case .chkbounds:
                if c.cst.items[cast(int, x.a)] != 0 && c.cst.items[cast(int, x.b)] != 0 &&
                   c.cbits.items[cast(int, x.a)] < c.cbits.items[cast(int, x.b)] || bounds_seen(c, a, x.*) {
                    x.* = Ins.{}
                }
            case .call, .calli, .callf, .frame_exit:
                c.epoch += 1
            case .intrin:
                switch cast(Intrin, truncate(u8, x.a)) {
                case .block_of:
                    if checked(c, list_at(m, x.b, 0)) { x.flags |= IRI_CHECKED }
                case .utf8_decode:
                    if checked(c, list_at(m, x.b, 0)) { x.flags |= IRI_CHECKED }
                    c.epoch += 1
                case .store, .copy, .fill, .init_header, .bump_gen, .type_name, .error_name, .error_message:
                    c.epoch += 1
                else:
                }
            else:
            }
            defs(m, x.*, &c.ops)
            for r in vec.view(&c.ops) {
                c.ver.items[cast(int, r)] += 1
                c.rootr.items[cast(int, r)] = 0
            }
            // derived references share their root's header
            if derived && x.dst != 0 {
                c.rootr.items[cast(int, x.dst)] = rr
                c.rootv.items[cast(int, x.dst)] = rv
            }
        }
    }
    // 2. registers read by live instructions, to a fixed point (backwards)
    changed := true
    while changed {
        changed = false
        k := fu.nblocks - 1
        while k >= 0 {
            bl := m.blocks.items[fu.block0 + k]
            j := bl.first + bl.n - 1
            while j >= bl.first {
                x := m.ins.items[j]
                if live(c, m, f, x) {
                    uses(m, x, &c.ops)
                    for r in vec.view(&c.ops) {
                        if r != 0 && c.need.items[cast(int, r)] == 0 {
                            c.need.items[cast(int, r)] = 1
                            changed = true
                        }
                    }
                }
                j -= 1
            }
            k -= 1
        }
    }
    // 3. compaction
    w := m.blocks.items[fu.block0].first
    end := w
    for k in 0..fu.nblocks {
        bl := &m.blocks.items[fu.block0 + k]
        first := w
        for j in bl.first..bl.first + bl.n {
            x := m.ins.items[j]
            if !live(c, m, f, x) { continue }
            m.ins.items[w] = x
            w += 1
        }
        end = bl.first + bl.n
        bl.first = first
        bl.n = w - first
    }
    for j in w..end { m.ins.items[j] = Ins.{} }
}

// Is x kept (it has an effect, can trap, or a live instruction reads its
// result)?
live :: fn(c: *Cleaner, m: *Module, f: u32, x: Ins) -> bool {
    if x.op == .nop { return false }
    if !pure(m, f, x) { return true }
    d := x.dst
    if x.op == .intrin {
        if list_len(m, x.dst) == 0 { return false }
        d = list_at(m, x.dst, 0)
    }
    return d != 0 && c.need.items[cast(int, d)] != 0
}

root :: fn(c: *Cleaner, r: u32) -> (u32, u32) {
    if c.rootr.items[cast(int, r)] == 0 { return r, c.ver.items[cast(int, r)] }
    return c.rootr.items[cast(int, r)], c.rootv.items[cast(int, r)]
}

// Has the header of reference register r been checked in this block (no
// call or raw write since)?  Marks it checked.
checked :: fn(c: *Cleaner, r: u32) -> bool {
    rr, rv := root(c, r)
    ri := cast(int, rr)
    if c.chke.items[ri] == c.epoch && c.chkv.items[ri] == rv + 1 { return true }
    c.chke.items[ri] = c.epoch
    c.chkv.items[ri] = rv + 1
    return false
}

// Was the same bounds check (same index and length registers, unchanged)
// done earlier in this block?  Records it (at most 16 per block).
bounds_seen :: fn(c: *Cleaner, a: *Allocator, x: Ins) -> bool {
    ka := cast(u64, x.a) << 32 | cast(u64, c.ver.items[cast(int, x.a)])
    kb := cast(u64, x.b) << 32 | cast(u64, c.ver.items[cast(int, x.b)])
    for i in 0..c.bchk.n / 2 {
        if c.bchk.items[2 * i] == ka && c.bchk.items[2 * i + 1] == kb { return true }
    }
    if c.bchk.n >= 32 { vec.clear(&c.bchk) }
    vec.push(&c.bchk, a, ka)
    vec.push(&c.bchk, a, kb)
    return false
}
