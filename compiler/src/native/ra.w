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
//
// Trace operations (ir.is_trace) take no position: they read their
// operand at the next instruction's, define nothing and are no calls (the
// wrappers save every register), so the intervals, and with them the
// allocation, are those of the same function built with
// --error-trace=off (decision 91; tools/asmdiff.py checks it).

// Allocatable registers: x19-x28 and d8-d15 callee-saved; x13-x15 and
// d20-d31 caller-saved.  Floats are numbered 64 + n in the save list.
RA :: struct {
    used:   vec.Vec(bool)     // per IR register: a parameter, read or written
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

// Does instruction x clobber the caller-saved registers?
is_call :: fn(g: *Gen, x: ir.Ins) -> bool {
    switch x.op {
    case .call, .calli, .callf, .frame_enter, .frame_exit: return true
    case .intrin:
        k := cast(ir.Intrin, truncate(u8, x.a))
        return k == .type_name || k == .error_name || k == .error_message || k == .utf8_decode || k == .ctx_save ||
            k == .ctx_restore || k == .static_key || k == .prof_now || k == .prof_record || k == .value_words ||
            k == .value_names || k == .trace_block || k == .trace_site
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
    vec.clear(&r.start)
    vec.clear(&r.end)
    vec.clear(&r.cross)
    vec.clear(&r.cand)
    vec.clear(&r.calls)
    for i in 0..nr {
        vec.push(&r.used, a, i > 0 && (i <= fu.nparams || g.ndef[i] > 0 || g.nuse[i] > 0))
        vec.push(&r.start, a, 0x7FFF_FFFF_FFFF_FFFF)
        vec.push(&r.end, a, -2)
        vec.push(&r.cross, a, false)
        vec.push(&r.cand, a, i > 0 && g.rcls.items[i] != CL_AGG && g.rcon.items[i] == 0 && g.rsz.items[i] > 0)
    }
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
    // local sets, positions, call positions
    pos: i64 = 0
    setjmp := false
    for k in 0..nb {
        bl_ := m.blocks.items[fu.block0 + k]
        vec.push(&r.bstart, a, pos)
        tk := tramp(m, bl_)
        for j in bl_.first..bl_.first + bl_.n {
            x := m.ins.items[j]
            ir.uses(m, x, &r.ops)
            for u in vec.view(&r.ops) {
                if u == 0 { continue }
                if r.cand.items[cast(int, u)] && !bit_has(&r.kill, k * nw, u) { bit_set(&r.gen, k * nw, u) }
            }
            ir.defs(m, x, &r.ops)
            for d in vec.view(&r.ops) {
                if d == 0 { continue }
                if r.cand.items[cast(int, d)] { bit_set(&r.kill, k * nw, d) }
            }
            if is_call(g, x) { vec.push(&r.calls, a, pos + 1) }
            if x.op == .intrin && cast(ir.Intrin, truncate(u8, x.a)) == .ctx_save { setjmp = true }
            if !ir.is_trace(x.op) && !tk { pos += 2 }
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
        if tramp(m, bl_) { continue }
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
            ir.uses(m, x, &r.ops)
            up := pos
            if x.op == .trap { up = pos + 2 }
            for u in vec.view(&r.ops) {
                if r.cand.items[cast(int, u)] { extend(r, u, up) }
            }
            ir.defs(m, x, &r.ops)
            for d in vec.view(&r.ops) {
                if r.cand.items[cast(int, d)] { extend(r, d, pos + 1) }
            }
            if !ir.is_trace(x.op) { pos += 2 }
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

// Is block b a trampoline, trace ops and a jmp (the lowerer's block for
// a `continue` or loop exit from a handler, placed after the others)? It
// takes no positions and extends no interval: every register live in it
// is live at the end of each predecessor and the start of its successor,
// where the intervals already overlap, it defines none, and the trace
// wrappers save every allocatable register; so the allocation is that of
// --error-trace=off, where the predecessors jump to the successor.
tramp :: fn(m: *ir.Module, b: ir.Block) -> bool {
    if b.n == 0 || m.ins.items[b.first + b.n - 1].op != .jmp { return false }
    for j in b.first..b.first + b.n - 1 {
        if !ir.is_trace(m.ins.items[j].op) { return false }
    }
    return b.n > 1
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

// An interval for sorting: (start, register), so the order is the same as
// a stable sort of the registers by start.
Start :: struct {
    start: i64
    v:     u32
}

sort_by_start :: fn(g: *Gen) {
    r := &g.ra
    n := r.order.n
    ks := vec.make(Start, g.a, n)
    defer vec.free_slice(g.a, ks)
    for i in 0..n {
        v := r.order.items[i]
        ks[i] = Start.{ start = r.start.items[cast(int, v)], v = v }
    }
    sort.sort(ks, fn(x: Start, y: Start) -> bool { return x.start < y.start || x.start == y.start && x.v < y.v })
    for i in 0..n { r.order.items[i] = ks[i].v }
}
