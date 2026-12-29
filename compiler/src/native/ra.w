// native/ra.w: register allocation (docs/native-aarch64.md §7).
//
// Integer and float IR registers (not aggregates, not block-0 constants)
// get machine registers by linear scan over live intervals:
//
// 1. Instructions are numbered in block order; instruction i reads its
//    operands at position 2i and writes its results at 2i + 1.
// 2. Liveness (live-in/live-out bitsets per block, iterated to a fixed
//    point over the CFG) gives each register one interval [first, last]
//    covering every position where it is live or defined.
// 3. An interval that contains a call position (2i + 1 of a call: after its
//    arguments are read, before its results are written) needs a
//    callee-saved register; others prefer caller-saved ones.
// 4. Intervals are processed by start; when no register is free, the
//    interval with the furthest end among the active ones and the new one
//    is spilled (it keeps its stack slot).
//
// A register keeps its machine register for its whole interval, across
// blocks, so no moves are needed at block boundaries.

// Allocatable registers: x19-x28 and d8-d15 callee-saved; x13-x15 and
// d20-d31 caller-saved.  Floats are numbered 64 + n in the save list.
RA :: struct {
    used:   vec.Vec(bool)     // per IR register: read or written somewhere
    nuse:   vec.Vec(u32)      // per IR register: number of reads
    start:  vec.Vec(i64)      // per IR register: interval (-1: none)
    end:    vec.Vec(i64)
    cross:  vec.Vec(bool)     // the interval contains a call
    cand:   vec.Vec(bool)     // a candidate for a machine register
    calls:  vec.Vec(i64)      // call positions, ascending
    live:   vec.Vec(u64)      // per block: live-in bitset (nw words), then live-out
    gen:    vec.Vec(u64)      // per block: upward-exposed uses
    kill:   vec.Vec(u64)      // per block: definitions
    tmp:    vec.Vec(u64)
    ops:    vec.Vec(u32)      // operand scratch
    order:  vec.Vec(u32)      // candidates sorted by start
    active: vec.Vec(u32)
    bstart: vec.Vec(i64)      // per block: position of its first instruction
    bend:   vec.Vec(i64)      // per block: position after its last instruction
    nw:     int
}

ra_release :: fn(g: *Gen) {
    a := g.a
    r := &g.ra
    vec.free(&r.used, a)
    vec.free(&r.nuse, a)
    vec.free(&r.start, a)
    vec.free(&r.end, a)
    vec.free(&r.cross, a)
    vec.free(&r.cand, a)
    vec.free(&r.calls, a)
    vec.free(&r.live, a)
    vec.free(&r.gen, a)
    vec.free(&r.kill, a)
    vec.free(&r.tmp, a)
    vec.free(&r.ops, a)
    vec.free(&r.order, a)
    vec.free(&r.active, a)
    vec.free(&r.bstart, a)
    vec.free(&r.bend, a)
}

// The registers instruction x reads (into r.ops).
uses_of :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    o := &g.ra.ops
    vec.clear(o)
    switch x.op {
    case .const_, .blob, .str_, .zero, .func, .frameref, .zone_begin, .zone_end, .frame_enter, .frame_exit,
         .jmp, .unreachable, .nop:
    case .mov, .neg, .abs, .not, .lnot, .cast_, .trunc, .bitcast_, .extract, .chkgen, .load, .refoff, .mkany,
         .chk, .chktid, .br, .switch_:
        vec.push(o, g.a, x.a)
    case .insert:
        vec.push(o, g.a, x.a)
        vec.push(o, g.a, x.dst)
    case .inserti:
        vec.push(o, g.a, x.a)
        vec.push(o, g.a, x.b)
        vec.push(o, g.a, x.dst)
    case .store:
        vec.push(o, g.a, x.a)
        if x.c != 0 { vec.push(o, g.a, x.c) }
    case .subslice, .chkslice:
        vec.push(o, g.a, x.a)
        vec.push(o, g.a, x.b)
        vec.push(o, g.a, x.c)
    case .count:
        if x.c != 0 { vec.push(o, g.a, x.c) }
    case .dstore:
        vec.push(o, g.a, x.a)
    case .trap, .ret:
        for i in 0..ir.list_len(m, x.a) { vec.push(o, g.a, ir.list_at(m, x.a, i)) }
    case .call, .intrin, .callf:
        for i in 0..ir.list_len(m, x.b) { vec.push(o, g.a, ir.list_at(m, x.b, i)) }
    case .calli:
        vec.push(o, g.a, x.a)
        for i in 0..ir.list_len(m, x.b) { vec.push(o, g.a, ir.list_at(m, x.b, i)) }
    else:
        // binary operators, comparisons, checked arithmetic, extracti,
        // refidx, chkbounds, chkstrb
        vec.push(o, g.a, x.a)
        vec.push(o, g.a, x.b)
    }
}

// The registers instruction x writes (into r.ops).
defs_of :: fn(g: *Gen, x: ir.Ins) {
    m := g.m
    o := &g.ra.ops
    vec.clear(o)
    switch x.op {
    case .call, .calli, .callf, .intrin:
        for i in 0..ir.list_len(m, x.dst) { vec.push(o, g.a, ir.list_at(m, x.dst, i)) }
    case .addc, .subc, .mulc:
        vec.push(o, g.a, x.dst)
        if x.c != 0 { vec.push(o, g.a, x.c) }
    case .store, .chkgen, .chkbounds, .chkslice, .chkstrb, .chk, .chktid, .trap, .zone_begin, .zone_end, .count,
         .frame_enter, .frame_exit, .jmp, .br, .switch_, .ret, .unreachable, .nop:
    else:
        if x.dst != 0 { vec.push(o, g.a, x.dst) }
    }
}

// Does instruction x clobber the caller-saved registers?
is_call :: fn(g: *Gen, x: ir.Ins) -> bool {
    switch x.op {
    case .call:
        k := g.fintr.items[cast(int, x.a)]
        return k == 0 || k == IN_CTX_SAVE || k == IN_CTX_RESTORE
    case .calli, .callf, .zone_begin, .zone_end, .count, .frame_enter, .frame_exit: return true
    case .intrin:
        k := cast(ir.Intrin, truncate(u8, x.a))
        return k == .type_name || k == .error_name || k == .error_message || k == .utf8_decode || k == .fmt_f64
    case .eq, .ne: return tkind(g, x.ty) == .string
    case .trap: return true     // its operands are read between runtime calls (ra_allocate)
    else: return false
    }
}

bit_set :: fn(v: *vec.Vec(u64), base: int, r: u32) {
    v.items[base + cast(int, r >> 6)] |= cast(u64, 1) << cast(u64, r & 63)
}

bit_has :: fn(v: *vec.Vec(u64), base: int, r: u32) -> bool {
    return v.items[base + cast(int, r >> 6)] & (cast(u64, 1) << cast(u64, r & 63)) != 0
}

// The successors of block k (into r.ops).
succs :: fn(g: *Gen, k: int) {
    m := g.m
    o := &g.ra.ops
    vec.clear(o)
    bl_ := m.blocks.items[g.fu.block0 + k]
    if bl_.n == 0 { return }
    x := m.ins.items[bl_.first + bl_.n - 1]
    switch x.op {
    case .jmp: vec.push(o, g.a, x.a)
    case .br:
        vec.push(o, g.a, x.b)
        vec.push(o, g.a, x.c)
    case .switch_:
        n := ir.list_len(m, x.b) / 2
        for i in 0..n { vec.push(o, g.a, ir.list_at(m, x.b, 2 * i + 1)) }
        vec.push(o, g.a, x.c)
    else:
    }
}

ra_allocate :: fn(g: *Gen) {
    a := g.a
    r := &g.ra
    m := g.m
    fu := g.fu
    nr := g.nr
    nb := fu.nblocks
    vec.clear(&r.used)
    vec.clear(&r.nuse)
    vec.clear(&r.start)
    vec.clear(&r.end)
    vec.clear(&r.cross)
    vec.clear(&r.cand)
    vec.clear(&r.calls)
    for i in 0..nr {
        vec.push(&r.used, a, false)
        vec.push(&r.nuse, a, 0)
        vec.push(&r.start, a, 0x7FFF_FFFF_FFFF_FFFF)
        vec.push(&r.end, a, -2)
        vec.push(&r.cross, a, false)
        vec.push(&r.cand, a, i > 0 && g.rcls.items[i] != CL_AGG && g.rcon.items[i] == 0 && g.rsz.items[i] > 0)
    }
    for p in 1..fu.nparams + 1 { r.used.items[p] = true }
    nw := (nr + 63) / 64
    r.nw = nw
    vec.clear(&r.live)
    vec.clear(&r.gen)
    vec.clear(&r.kill)
    vec.clear(&r.bstart)
    vec.clear(&r.bend)
    for i in 0..2 * nb * nw { vec.push(&r.live, a, 0) }
    for i in 0..nb * nw {
        vec.push(&r.gen, a, 0)
        vec.push(&r.kill, a, 0)
    }
    // local sets, positions, used flags, call positions
    pos: i64 = 0
    setjmp := false
    for k in 0..nb {
        bl_ := m.blocks.items[fu.block0 + k]
        vec.push(&r.bstart, a, pos)
        for j in bl_.first..bl_.first + bl_.n {
            x := m.ins.items[j]
            uses_of(g, x)
            for u in vec.view(&r.ops) {
                if u == 0 { continue }
                r.used.items[cast(int, u)] = true
                r.nuse.items[cast(int, u)] += 1
                if r.cand.items[cast(int, u)] && !bit_has(&r.kill, k * nw, u) { bit_set(&r.gen, k * nw, u) }
            }
            defs_of(g, x)
            for d in vec.view(&r.ops) {
                if d == 0 { continue }
                r.used.items[cast(int, d)] = true
                if r.cand.items[cast(int, d)] { bit_set(&r.kill, k * nw, d) }
            }
            if is_call(g, x) { vec.push(&r.calls, a, pos + 1) }
            if x.op == .call && g.fintr.items[cast(int, x.a)] == IN_CTX_SAVE { setjmp = true }
            pos += 2
        }
        vec.push(&r.bend, a, pos)
    }
    // liveness to a fixed point (blocks backwards)
    changed := true
    while changed {
        changed = false
        k := nb - 1
        while k >= 0 {
            succs(g, k)
            ob := (nb + k) * nw
            for s in vec.view(&r.ops) {
                ib := cast(int, s) * nw
                for w in 0..nw {
                    x := r.live.items[ob + w] | r.live.items[ib + w]
                    if x != r.live.items[ob + w] {
                        r.live.items[ob + w] = x
                        changed = true
                    }
                }
            }
            ib := k * nw
            for w in 0..nw {
                x := r.gen.items[k * nw + w] | r.live.items[ob + w] & ~r.kill.items[k * nw + w]
                if x != r.live.items[ib + w] {
                    r.live.items[ib + w] = x
                    changed = true
                }
            }
            k -= 1
        }
    }
    // intervals
    pos = 0
    for k in 0..nb {
        bl_ := m.blocks.items[fu.block0 + k]
        bs := r.bstart.items[k]
        be := r.bend.items[k]
        for w in 0..nw {
            lin := r.live.items[k * nw + w]
            lout := r.live.items[(nb + k) * nw + w]
            if lin | lout == 0 { continue }
            for bit in 0..64 {
                v := cast(u32, w * 64 + bit)
                if lin & (cast(u64, 1) << cast(u64, bit)) != 0 { extend(r, v, bs) }
                if lout & (cast(u64, 1) << cast(u64, bit)) != 0 { extend(r, v, be) }
            }
        }
        for j in bl_.first..bl_.first + bl_.n {
            x := m.ins.items[j]
            uses_of(g, x)
            up := pos
            if x.op == .trap { up = pos + 2 }
            for u in vec.view(&r.ops) {
                if r.cand.items[cast(int, u)] { extend(r, u, up) }
            }
            defs_of(g, x)
            for d in vec.view(&r.ops) {
                if r.cand.items[cast(int, d)] { extend(r, d, pos + 1) }
            }
            pos += 2
        }
    }
    // parameters are defined at entry
    for p in 1..fu.nparams + 1 {
        if r.cand.items[p] { extend(r, cast(u32, p), -1) }
    }
    // calls inside intervals
    for v in 1..nr {
        if !r.cand.items[v] || r.end.items[v] < r.start.items[v] { continue }
        r.cross.items[v] = crosses(r, r.start.items[v], r.end.items[v])
        // ctx_restore resumes with the callee-saved registers of the
        // ctx_save: a value live across a call stays in its slot
        if setjmp && r.cross.items[v] { r.cand.items[v] = false }
    }
    linear_scan(g)
}

// Grows the interval of v to contain position p (empty: end < start).
extend :: fn(r: *RA, v: u32, p: i64) {
    i := cast(int, v)
    if p < r.start.items[i] { r.start.items[i] = p }
    if p > r.end.items[i] { r.end.items[i] = p }
}

crosses :: fn(r: *RA, s: i64, e: i64) -> bool {
    // the first call position > s
    lo := 0
    hi := r.calls.n
    while lo < hi {
        mid := (lo + hi) / 2
        if r.calls.items[mid] <= s { lo = mid + 1 } else { hi = mid }
    }
    return lo < r.calls.n && r.calls.items[lo] < e
}

CALLEE_X :: [10]u32.{ 19, 20, 21, 22, 23, 24, 25, 26, 27, 28 }
CALLER_X :: [3]u32.{ 13, 14, 15 }
CALLEE_D :: [8]u32.{ 8, 9, 10, 11, 12, 13, 14, 15 }
CALLER_D :: [12]u32.{ 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31 }

linear_scan :: fn(g: *Gen) {
    r := &g.ra
    a := g.a
    nr := g.nr
    vec.clear(&r.order)
    for v in 1..nr {
        if r.cand.items[v] && r.used.items[v] && r.end.items[v] >= r.start.items[v] {
            vec.push(&r.order, a, cast(u32, v))
        }
    }
    // sort by start (insertion sort on runs is too slow for big functions: merge sort)
    sort_by_start(g)
    // free[class][reg] flags as bitmasks
    xfree: u64 = 0
    dfree: u64 = 0
    for x in CALLEE_X { xfree |= cast(u64, 1) << cast(u64, x) }
    for x in CALLER_X { xfree |= cast(u64, 1) << cast(u64, x) }
    for d in CALLEE_D { dfree |= cast(u64, 1) << cast(u64, d) }
    for d in CALLER_D { dfree |= cast(u64, 1) << cast(u64, d) }
    usedmask_x: u64 = 0
    usedmask_d: u64 = 0
    vec.clear(&r.active)
    for v in vec.view(&r.order) {
        vi := cast(int, v)
        s := r.start.items[vi]
        // expire
        k := 0
        while k < r.active.n {
            w := r.active.items[k]
            if r.end.items[cast(int, w)] < s {
                p := g.rreg.items[cast(int, w)] - 1
                if g.rcls.items[cast(int, w)] == CL_FLT { dfree |= cast(u64, 1) << cast(u64, p) } else { xfree |= cast(u64, 1) << cast(u64, p) }
                r.active.items[k] = r.active.items[r.active.n - 1]
                r.active.n -= 1
                continue
            }
            k += 1
        }
        isf := g.rcls.items[vi] == CL_FLT
        cr := r.cross.items[vi]
        p := pick(isf, cr, xfree, dfree)
        if p < 0 {
            // spill the active interval of the same kind that ends last, if it ends after v
            best := -1
            for i in 0..r.active.n {
                w := cast(int, r.active.items[i])
                if (g.rcls.items[w] == CL_FLT) != isf { continue }
                q := g.rreg.items[w] - 1
                if cr && !callee_saved(isf, q) { continue }
                if best < 0 || r.end.items[w] > r.end.items[cast(int, r.active.items[best])] { best = i }
            }
            if best < 0 { continue }
            w := cast(int, r.active.items[best])
            if r.end.items[w] <= r.end.items[vi] { continue }
            p = cast(int, g.rreg.items[w]) - 1
            g.rreg.items[w] = 0
            r.active.items[best] = r.active.items[r.active.n - 1]
            r.active.n -= 1
        } else {
            if isf { dfree &= ~(cast(u64, 1) << cast(u64, p)) } else { xfree &= ~(cast(u64, 1) << cast(u64, p)) }
        }
        g.rreg.items[vi] = cast(u32, p) + 1
        vec.push(&r.active, a, v)
        if isf { usedmask_d |= cast(u64, 1) << cast(u64, p) } else { usedmask_x |= cast(u64, 1) << cast(u64, p) }
    }
    // callee-saved registers to save
    vec.clear(&g.saves)
    for x in CALLEE_X {
        if usedmask_x & (cast(u64, 1) << cast(u64, x)) != 0 { vec.push(&g.saves, a, x) }
    }
    for d in CALLEE_D {
        if usedmask_d & (cast(u64, 1) << cast(u64, d)) != 0 { vec.push(&g.saves, a, 64 + d) }
    }
}

callee_saved :: fn(isf: bool, p: u32) -> bool {
    if isf { return p >= 8 && p <= 15 }
    return p >= 19 && p <= 28
}

// A free register: for intervals crossing calls only callee-saved ones,
// otherwise caller-saved first.
pick :: fn(isf: bool, cross: bool, xfree: u64, dfree: u64) -> int {
    if isf {
        if !cross {
            for d in CALLER_D {
                if dfree & (cast(u64, 1) << cast(u64, d)) != 0 { return cast(int, d) }
            }
        }
        for d in CALLEE_D {
            if dfree & (cast(u64, 1) << cast(u64, d)) != 0 { return cast(int, d) }
        }
        return -1
    }
    if !cross {
        for x in CALLER_X {
            if xfree & (cast(u64, 1) << cast(u64, x)) != 0 { return cast(int, x) }
        }
    }
    for x in CALLEE_X {
        if xfree & (cast(u64, 1) << cast(u64, x)) != 0 { return cast(int, x) }
    }
    return -1
}

sort_by_start :: fn(g: *Gen) {
    r := &g.ra
    n := r.order.n
    if n < 2 { return }
    tmp := vec.make(u32, g.a, n)
    defer vec.free_slice(g.a, tmp)
    w := 1
    src := r.order.items[..n]
    while w < n {
        i := 0
        while i < n {
            mid := min(i + w, n)
            hi := min(i + 2 * w, n)
            a := i
            b_ := mid
            k := i
            while a < mid || b_ < hi {
                if b_ >= hi || a < mid && r.start.items[cast(int, src[a])] <= r.start.items[cast(int, src[b_])] {
                    tmp[k] = src[a]
                    a += 1
                } else {
                    tmp[k] = src[b_]
                    b_ += 1
                }
                k += 1
            }
            i += 2 * w
        }
        for j in 0..n { src[j] = tmp[j] }
        w *= 2
    }
}
