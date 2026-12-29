// interp/exec.w: the main loop (ir.md §7.2).
//
// One `switch` over prepared instructions with an explicit call stack:
// W calls never recurse in the host (only host functions that call back
// into W nest a new `exec`).  Every helper that can trap returns false
// after recording the report; the loop then returns false at once.

r64 :: unsafe fn(fp: rawptr, off: u32) -> u64 { return raw.load(u64, raw.offset(fp, cast(int, off))) }
w64 :: unsafe fn(fp: rawptr, off: u32, v: u64) { raw.store(raw.offset(fp, cast(int, off)), v) }
rf64 :: unsafe fn(fp: rawptr, off: u32) -> f64 { return raw.load(f64, raw.offset(fp, cast(int, off))) }
rf32 :: unsafe fn(fp: rawptr, off: u32) -> f32 { return raw.load(f32, raw.offset(fp, cast(int, off))) }
wf64 :: unsafe fn(fp: rawptr, off: u32, v: f64) { raw.store(raw.offset(fp, cast(int, off)), v) }
wf32 :: unsafe fn(fp: rawptr, off: u32, v: f32) {
    raw.store(raw.offset(fp, cast(int, off)), cast(u64, 0))
    raw.store(raw.offset(fp, cast(int, off)), v)
}
at :: unsafe fn(fp: rawptr, off: u32) -> rawptr { return raw.offset(fp, cast(int, off)) }

b2u :: fn(b: bool) -> u64 {
    if b { return 1 }
    return 0
}

// Reads a value of kind k (n bytes in memory) at p into register slot q.
load_val :: unsafe fn(q: rawptr, p: rawptr, k: u16, n: u32) {
    switch k {
    case VK_I8: raw.store(q, bitcast(u64, cast(i64, raw.load(i8, p))))
    case VK_U8: raw.store(q, cast(u64, raw.load(u8, p)))
    case VK_I16: raw.store(q, bitcast(u64, cast(i64, raw.load(i16, p))))
    case VK_U16: raw.store(q, cast(u64, raw.load(u16, p)))
    case VK_I32: raw.store(q, bitcast(u64, cast(i64, raw.load(i32, p))))
    case VK_U32: raw.store(q, cast(u64, raw.load(u32, p)))
    case VK_I64, VK_U64, VK_F64: raw.store(q, raw.load(u64, p))
    case VK_F32:
        raw.store(q, cast(u64, 0))
        raw.store(q, raw.load(u32, p))
    else: raw.copy(q, p, cast(int, n))
    }
}

// Writes register slot q (value kind k, n bytes in memory) to p.
store_val :: unsafe fn(p: rawptr, q: rawptr, k: u16, n: u32) {
    switch k {
    case VK_I8, VK_U8: raw.store(p, raw.load(u8, q))
    case VK_I16, VK_U16: raw.store(p, raw.load(u16, q))
    case VK_I32, VK_U32, VK_F32: raw.store(p, raw.load(u32, q))
    case VK_I64, VK_U64, VK_F64: raw.store(p, raw.load(u64, q))
    else: raw.copy(p, q, cast(int, n))
    }
}

// The generation check of the reference in register slot q (site e):
// false after a `stale` or `poison` trap.
check_gen :: unsafe fn(it: *Interp, q: rawptr, e: u32) -> bool {
    addr := raw.load(u64, q)
    gen := raw.load(u32, raw.offset(q, 8))
    hoff := cast(u64, raw.load(u32, raw.offset(q, 12)))
    h, ok := ptr(it, addr -% hoff, 16)
    if ok && raw.load(u32, h) == gen { return true }
    return stale_trap(it, addr -% hoff, gen, e, ok)
}

// The current frame's base on the value stack.
frame_ptr :: unsafe fn(it: *Interp) -> rawptr {
    return raw.offset(it.vbase, it.frames.items[it.frames.n - 1].fp)
}

FSIZE :: size_of(Frame)

// The segment tables of the main loop.
Segs :: struct {
    base: rawptr
    size: rawptr
    n:    u64
}

segs_of :: unsafe fn(it: *Interp) -> Segs {
    return Segs.{ base = raw.slice_block(it.sbase.items).addr, size = raw.slice_block(it.ssize.items).addr,
        n = cast(u64, it.sbase.n) }
}

// The host pointer of n bytes at addr (false: not accessible).
fptr :: unsafe fn(sg: Segs, addr: u64, n: u64) -> (rawptr, bool) {
    s := addr >> 32
    o := addr & 0xFFFF_FFFF
    if s >= sg.n { return sg.base, false }
    k := bitcast(i64, s) *% 8
    if o + n > raw.load(u64, raw.offset(sg.size, k)) { return sg.base, false }
    return raw.offset(raw.load(rawptr, raw.offset(sg.base, k)), bitcast(i64, o)), true
}

code_ptr :: unsafe fn(it: *Interp) -> rawptr {
    return raw.slice_block(it.code.items).addr
}

// Runs from instruction `entry` of the top frame until the frame that
// was pushed by the host (call_pc -1) returns.  False: trapped.
pub exec :: unsafe fn(it: *Interp, entry: int) -> bool {
    fp := frame_ptr(it)
    code := code_ptr(it)
    sg := segs_of(it)
    xlp := raw.slice_block(it.xl.items).addr
    pfp := raw.slice_block(it.pfn.items).addr
    npf := cast(u32, it.pfn.n)
    vbase := it.vbase
    frp := raw.slice_block(it.frames.items).addr     // preallocated: MAX_FRAMES + 1 frames
    fo := it.frames.items[it.frames.n - 1].fp
    fs := it.frames.items[it.frames.n - 1].size
    pc := entry
    budget := it.steps >= 0
    cnt: u64 = 0       // instructions executed (added to it.icount on exit)
    while true {
        x := raw.load(XIns, raw.offset(code, pc *% XSIZE))
        pc +%= 1
        cnt +%= 1
        switch x.op {
        case .mov8:
            w64(fp, x.a, r64(fp, x.b))
        case .const_:
            w64(fp, x.a, cast(u64, x.b) | cast(u64, x.c) << 32)
        case .add64:
            r, ok := add_checked(bitcast(i64, r64(fp, x.b)), bitcast(i64, r64(fp, x.c)))
            if !ok { return fin(it, cnt, overflow_trap(it, x)) }
            w64(fp, x.a, bitcast(u64, r))
        case .sub64:
            r, ok := sub_checked(bitcast(i64, r64(fp, x.b)), bitcast(i64, r64(fp, x.c)))
            if !ok { return fin(it, cnt, overflow_trap(it, x)) }
            w64(fp, x.a, bitcast(u64, r))
        case .addw64:
            w64(fp, x.a, r64(fp, x.b) +% r64(fp, x.c))
        case .subw64:
            w64(fp, x.a, r64(fp, x.b) -% r64(fp, x.c))
        case .lt64:
            w64(fp, x.a, b2u(bitcast(i64, r64(fp, x.b)) < bitcast(i64, r64(fp, x.c))))
        case .le64:
            w64(fp, x.a, b2u(bitcast(i64, r64(fp, x.b)) <= bitcast(i64, r64(fp, x.c))))
        case .gt64:
            w64(fp, x.a, b2u(bitcast(i64, r64(fp, x.b)) > bitcast(i64, r64(fp, x.c))))
        case .ge64:
            w64(fp, x.a, b2u(bitcast(i64, r64(fp, x.b)) >= bitcast(i64, r64(fp, x.c))))
        case .eq64:
            w64(fp, x.a, b2u(r64(fp, x.b) == r64(fp, x.c)))
        case .ne64:
            w64(fp, x.a, b2u(r64(fp, x.b) != r64(fp, x.c)))
        case .ltu64:
            w64(fp, x.a, b2u(r64(fp, x.b) < r64(fp, x.c)))
        case .jmp:
            if budget && !step(it, x) { return fin(it, cnt, false) }
            pc = cast(int, x.a)
        case .br:
            if budget && !step(it, x) { return fin(it, cnt, false) }
            if r64(fp, x.a) & 0xFF != 0 { pc = cast(int, x.b) } else { pc = cast(int, x.c) }
        case .load8:
            p, ok := fptr(sg, raw.load(u64, at(fp, x.b)) +% cast(u64, x.c), 8)
            if !ok { return fin(it, cnt, access_trap(it, x)) }
            w64(fp, x.a, raw.load(u64, p))
        case .store8:
            p, ok := fptr(sg, raw.load(u64, at(fp, x.a)) +% cast(u64, x.b), 8)
            if !ok { return fin(it, cnt, access_trap(it, x)) }
            raw.store(p, r64(fp, x.c))
        case .chkgen:
            q := at(fp, x.a)
            hoff := cast(u64, raw.load(u32, raw.offset(q, 12)))
            h, ok := fptr(sg, raw.load(u64, q) -% hoff, 16)
            if !ok || raw.load(u32, h) != raw.load(u32, raw.offset(q, 8)) {
                if !check_gen(it, q, x.e) { return fin(it, cnt, false) }
            }
        case .refidx:
            q := at(fp, x.b)
            d := at(fp, x.a)
            k := r64(fp, x.c) *% cast(u64, x.d)
            raw.store(d, raw.load(u64, q) +% k)
            raw.store(raw.offset(d, 8), raw.load(u32, raw.offset(q, 8)))
            raw.store(raw.offset(d, 12), raw.load(u32, raw.offset(q, 12)) +% truncate(u32, k))
        case .refoff:
            q := at(fp, x.b)
            d := at(fp, x.a)
            raw.store(d, raw.load(u64, q) +% cast(u64, x.c))
            raw.store(raw.offset(d, 8), raw.load(u32, raw.offset(q, 8)))
            raw.store(raw.offset(d, 12), raw.load(u32, raw.offset(q, 12)) +% x.c)
        case .chkbounds:
            if r64(fp, x.a) >= r64(fp, x.b) { return fin(it, cnt, bounds_trap(it, x, fp)) }
        case .call, .calli:
            if budget && !step(it, x) { return fin(it, cnt, false) }
            f: u32 = x.a
            if x.op == .calli {
                fv := r64(fp, x.a)
                if fv >> 32 != SEG_CODE || fv & 0xFFFF_FFFF == 0 { return fin(it, cnt, poison_call(it, x, fv)) }
                if fv & HOSTBIT != 0 {
                    if !host_call(it, truncate(u32, fv & 0x7FFF_FFFF), x, fp) { return fin(it, cnt, false) }
                    fp = frame_ptr(it)
                    code = code_ptr(it)
                    xlp = raw.slice_block(it.xl.items).addr
                    pfp = raw.slice_block(it.pfn.items).addr
                    npf = cast(u32, it.pfn.n)
                    sg = segs_of(it)
                    continue
                }
                f = truncate(u32, fv)
            }
            if f >= npf || raw.load(i64, raw.offset(pfp, cast(i64, f) *% 24)) < 0 {
                if !prepare(it, f) { return fin(it, cnt, unsupported_call(it, x, f)) }
                code = code_ptr(it)
                xlp = raw.slice_block(it.xl.items).addr
                pfp = raw.slice_block(it.pfn.items).addr
                npf = cast(u32, it.pfn.n)
                sg = segs_of(it)
            }
            pe := raw.offset(pfp, cast(i64, f) *% 24)
            pent := raw.load(i64, pe)
            psize := raw.load(i64, raw.offset(pe, 8))
            pl := raw.load(i64, raw.offset(pe, 16))
            nfo := fo +% fs
            if it.frames.n >= MAX_FRAMES || nfo +% psize > VSTACK { return fin(it, cnt, resource_trap(it, x, "stack overflow")) }
            nfp := raw.offset(vbase, nfo)
            np := cast(i64, raw.load(u32, raw.offset(xlp, pl *% 4)))
            al := cast(i64, x.b) +% 1
            for i in 0..np {
                poff := raw.load(u32, raw.offset(xlp, (pl +% 1 +% 2 *% i) *% 4))
                psz := raw.load(u32, raw.offset(xlp, (pl +% 2 +% 2 *% i) *% 4))
                src := raw.load(u32, raw.offset(xlp, (al +% i) *% 4))
                if psz == 8 { w64(nfp, poff, r64(fp, src)) } else { raw.copy(at(nfp, poff), at(fp, src), cast(int, psz)) }
            }
            ds := -1
            if x.f != 0 { ds = callee_slot(it, x, fp, fo) }
            vec.push(&it.frames, it.a, Frame.{ f = f, call_pc = pc -% 1, fp = nfo, size = psize, bsp = it.bsp, ds = ds })
            fp = nfp
            fo = nfo
            fs = psize
            pc = pent
        case .ret:
            rl := cast(i64, x.a)
            n := cast(i64, raw.load(u32, raw.offset(xlp, rl *% 4)))
            k := it.frames.n -% 1
            cpc := raw.load(int, raw.offset(frp, k *% FSIZE +% 8))
            it.frames.n = k
            if cpc < 0 {
                it.res.n = 0
                for i in 0..n {
                    off := raw.load(u32, raw.offset(xlp, (rl +% 1 +% 2 *% i) *% 4))
                    sz := raw.load(u32, raw.offset(xlp, (rl +% 2 +% 2 *% i) *% 4))
                    for j in 0..cast(int, sz) { vec.push(&it.res, it.a, raw.load(u8, raw.offset(fp, cast(int, off) +% j))) }
                }
                return fin(it, cnt, true)
            }
            cx := raw.load(XIns, raw.offset(code, cpc *% XSIZE))
            fo = raw.load(int, raw.offset(frp, (k -% 1) *% FSIZE +% 16))
            fs = raw.load(int, raw.offset(frp, (k -% 1) *% FSIZE +% 24))
            cfp := raw.offset(vbase, fo)
            dl := cast(i64, cx.c) +% 1
            for i in 0..n {
                off := raw.load(u32, raw.offset(xlp, (rl +% 1 +% 2 *% i) *% 4))
                sz := raw.load(u32, raw.offset(xlp, (rl +% 2 +% 2 *% i) *% 4))
                d := raw.load(u32, raw.offset(xlp, (dl +% i) *% 4))
                if sz == 8 { w64(cfp, d, r64(fp, off)) } else { raw.copy(at(cfp, d), at(fp, off), cast(int, sz)) }
            }
            fp = cfp
            pc = cpc +% 1
        else:
            pc = exec_rare(it, x, fp, pc)
            if pc < 0 { return fin(it, cnt, false) }
            sg = segs_of(it)
        }
    }
    return fin(it, cnt, false)
}

fin :: fn(it: *Interp, n: u64, ok: bool) -> bool {
    it.icount +%= n
    return ok
}

// One step of the budget (compile-time evaluation): false after `step limit`.
step :: fn(it: *Interp, x: XIns) -> bool {
    if it.steps == 0 { return step_trap(it, x) }
    it.steps -= 1
    return true
}

// Enters IR function f from the call instruction x at index cpc.
enter :: unsafe fn(it: *Interp, f: u32, x: XIns, cpc: int, fp: rawptr) -> bool {
    if cast(int, f) >= it.pfn.n || it.pfn.items[cast(int, f)].entry < 0 {
        if !prepare(it, f) { return unsupported_call(it, x, f) }
    }
    p := it.pfn.items[cast(int, f)]
    top := it.frames.items[it.frames.n - 1]
    nfp := top.fp + top.size
    if it.frames.n >= MAX_FRAMES || nfp + p.size > VSTACK { return resource_trap(it, x, "stack overflow") }
    // arguments: caller registers to the callee's parameters
    np := cast(int, it.xl.items[p.params])
    al := cast(int, x.b)
    nfpp := raw.offset(it.vbase, nfp)
    for i in 0..np {
        poff := it.xl.items[p.params + 1 + 2 * i]
        psz := it.xl.items[p.params + 2 + 2 * i]
        raw.copy(at(nfpp, poff), at(fp, it.xl.items[al + 1 + i]), cast(int, psz))
    }
    vec.push(&it.frames, it.a, Frame.{ f = f, call_pc = cpc, fp = nfp, size = p.size, bsp = it.bsp, ds = -1 })
    return true
}

// spec §10.5: the detail slot of the callee of call x (x.f != 0) made in
// the frame at value stack offset fo: the caller's zeroed detail register,
// or the caller's own slot (forwarding).
callee_slot :: unsafe fn(it: *Interp, x: XIns, fp: rawptr, fo: int) -> int {
    if x.f == DFWD { return it.frames.items[it.frames.n - 1].ds }
    raw.fill(at(fp, x.d), 0, cast(int, x.f))
    return fo + cast(int, x.d)
}

// The detail slot a host function called by x fills, or 0.
host_slot :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> rawptr {
    none_: rawptr
    if x.f == 0 { return none_ }
    ds := callee_slot(it, x, fp, it.frames.items[it.frames.n - 1].fp)
    if ds < 0 { return none_ }
    return raw.offset(it.vbase, ds)
}

// The less frequent instructions.
// Returns the next instruction index, or -1 after a trap.
exec_rare :: unsafe fn(it: *Interp, x: XIns, fp: rawptr, pc: int) -> int {
    if !rare(it, x, fp) { return -1 }
    if x.op == .switch_ { return switch_target(it, x, fp) }
    return pc
}

switch_target :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> int {
    v := r64(fp, x.a)
    l := cast(int, x.b)
    n := cast(int, it.xl.items[l])
    for i in 0..n {
        c := cast(u64, it.xl.items[l + 1 + 3 * i]) | cast(u64, it.xl.items[l + 2 + 3 * i]) << 32
        if c == v { return cast(int, it.xl.items[l + 3 + 3 * i]) }
    }
    return cast(int, x.c)
}

rare :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    switch x.op {
    case .dstore:
        ds := it.frames.items[it.frames.n - 1].ds
        if ds >= 0 { raw.copy(raw.offset(it.vbase, ds), at(fp, x.a), cast(int, x.c)) }
    case .copyblob:
        raw.copy(at(fp, x.a), raw.offset(raw.slice_block(it.pool.items).addr, cast(int, x.b)), cast(int, x.c))
    case .zero_n:
        raw.fill(at(fp, x.a), 0, cast(int, x.c))
    case .mov:
        raw.copy(at(fp, x.a), at(fp, x.b), cast(int, x.c))
    case .add, .sub, .mul, .div, .rem, .addw, .subw, .mulw, .and_, .or_, .xor, .min, .max:
        return binop(it, x, fp)
    case .eq, .ne, .lt, .le, .gt, .ge:
        return compare(it, x, fp)
    case .neg, .abs, .not, .lnot:
        return unop(it, x, fp)
    case .shl, .shr:
        return shift(it, x, fp)
    case .addc, .subc, .mulc:
        checked(x, fp)
    case .cast_:
        return cast_op(it, x, fp)
    case .trunc:
        w64(fp, x.a, ext(r64(fp, x.b), x.v))
    case .bitcast_:
        v := r64(fp, x.b)
        if x.v == VK_F32 || cast(u16, x.d) == VK_F32 { v &= 0xFFFF_FFFF }
        if x.v != VK_F32 && x.v != VK_F64 { v = ext(v, x.v) }
        w64(fp, x.a, v)
    case .extract:
        load_val(at(fp, x.a), at(fp, x.b + x.c), x.v, x.d)
    case .insert:
        store_val(at(fp, x.a + x.c), at(fp, x.b), x.v, x.d)
    case .extracti:
        i := r64(fp, x.c)
        load_val(at(fp, x.a), raw.offset(at(fp, x.b), cast(int, i) * cast(int, x.d)), x.v, x.d)
    case .inserti:
        i := r64(fp, x.b)
        store_val(raw.offset(at(fp, x.a), cast(int, i) * cast(int, x.d)), at(fp, x.c), x.v, x.d)
    case .load:
        p, ok := ptr(it, r64(fp, x.b) +% cast(u64, x.c), cast(u64, x.d))
        if !ok { return access_trap(it, x) }
        load_val(at(fp, x.a), p, x.v, x.d)
    case .store:
        p, ok := ptr(it, r64(fp, x.a) +% cast(u64, x.b), cast(u64, x.d))
        if !ok { return access_trap(it, x) }
        if x.c == NOREG { raw.fill(p, 0, cast(int, x.d)) } else { store_val(p, at(fp, x.c), x.v, x.d) }
    case .refoff:
        q := at(fp, x.b)
        d := at(fp, x.a)
        raw.store(d, raw.load(u64, q) +% cast(u64, x.c))
        raw.store(raw.offset(d, 8), raw.load(u32, raw.offset(q, 8)))
        raw.store(raw.offset(d, 12), raw.load(u32, raw.offset(q, 12)) +% x.c)
    case .refidx:
        q := at(fp, x.b)
        d := at(fp, x.a)
        k := r64(fp, x.c) *% cast(u64, x.d)
        raw.store(d, raw.load(u64, q) +% k)
        raw.store(raw.offset(d, 8), raw.load(u32, raw.offset(q, 8)))
        raw.store(raw.offset(d, 12), raw.load(u32, raw.offset(q, 12)) +% truncate(u32, k))
    case .subslice:
        q := at(fp, x.b)
        d := at(fp, x.a)
        lo := r64(fp, x.c)
        hi := r64(fp, x.d)
        k := lo *% cast(u64, x.f)
        raw.store(d, raw.load(u64, q) +% k)
        raw.store(raw.offset(d, 8), raw.load(u32, raw.offset(q, 8)))
        raw.store(raw.offset(d, 12), raw.load(u32, raw.offset(q, 12)) +% truncate(u32, k))
        raw.store(raw.offset(d, 16), hi -% lo)
    case .frameref:
        fr := it.frames.items[it.frames.n - 1]
        d := at(fp, x.a)
        addr := fr.box + cast(u64, x.b)
        raw.store(d, SEG_FRAME << 32 | addr)
        raw.store(raw.offset(d, 8), get_u32(it, SEG_FRAME << 32 | fr.hdr))
        raw.store(raw.offset(d, 12), truncate(u32, addr - fr.hdr))
    case .mkany:
        q := at(fp, x.b)
        d := at(fp, x.a)
        raw.copy(d, q, 16)
        raw.store(raw.offset(d, 16), x.c)
        raw.store(raw.offset(d, 20), cast(u32, 0))
    case .chkslice:
        lo := r64(fp, x.a)
        hi := r64(fp, x.b)
        if lo > hi || hi > r64(fp, x.c) { return slice_trap(it, x, fp) }
    case .chkstrb:
        return check_strb(it, x, fp)
    case .chk:
        if r64(fp, x.a) & 0xFF == 0 { return check_trap(it, x, fp) }
    case .chktid:
        tid := raw.load(u32, at(fp, x.a + 16))
        if tid != x.b { return any_trap(it, x, tid) }
    case .trap:
        return explicit_trap(it, x, fp)
    case .callf:
        return foreign_call(it, x, fp)
    case .intrin:
        return intrinsic(it, x, fp)
    case .zone_begin:
        if it.instrument { rec_begin(it, x.a, x.b) }
    case .zone_end:
        if it.instrument { rec_end(it) }
    case .count:
        if it.instrument {
            v: i64 = 1
            if x.c != NOREG { v = bitcast(i64, r64(fp, x.c)) }
            rec_count(it, x.a, x.b, v)
        }
    case .frame_enter:
        return frame_enter(it, x)
    case .frame_exit:
        k := it.frames.n - 1
        fr := it.frames.items[k]
        if !frame_retire(it, k) { return resource_trap(it, x, "frame region") }
        it.bsp = fr.bsp
    case .switch_:
    case .unreachable:
        return internal_trap(it, x, "unreachable code was executed")
    else:
        return internal_trap(it, x, "unknown instruction")
    }
    return true
}

frame_enter :: unsafe fn(it: *Interp, x: XIns) -> bool {
    k := it.frames.n - 1
    base := (it.bsp + 15) & ~cast(u64, 15)
    end := base + cast(u64, x.a)
    if end > FRAME_END { return frame_region_trap(it) }
    grow(it, SEG_FRAME, end)
    h := frame_header(it, k)
    fr := &it.frames.items[k]
    fr.box = base
    fr.hdr = h
    fr.bsp = it.bsp
    it.bsp = end
    return true
}

// ---- arithmetic -----------------------------------------------------------------------------------

is_signed_k :: fn(k: u16) -> bool { return k <= VK_I64 }

kbits :: fn(k: u16) -> u64 { return cast(u64, ksize(k)) * 8 }

min_of :: fn(k: u16) -> u64 {
    switch k {
    case VK_I8: return bitcast(u64, cast(i64, -128))
    case VK_I16: return bitcast(u64, cast(i64, -32768))
    case VK_I32: return bitcast(u64, cast(i64, -2147483648))
    case VK_I64: return 0x8000_0000_0000_0000
    else: return 0
    }
}

binop :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    k := x.v
    if k == VK_F64 {
        p := rf64(fp, x.b)
        q := rf64(fp, x.c)
        r := 0.0
        switch x.op {
        case .add: r = p + q
        case .sub: r = p - q
        case .mul: r = p * q
        case .div: r = p / q
        case .min: r = min(p, q)
        case .max: r = max(p, q)
        else: return internal_trap(it, x, "bad float operation")
        }
        wf64(fp, x.a, r)
        return true
    }
    if k == VK_F32 {
        p := rf32(fp, x.b)
        q := rf32(fp, x.c)
        r: f32 = 0.0
        switch x.op {
        case .add: r = p + q
        case .sub: r = p - q
        case .mul: r = p * q
        case .div: r = p / q
        case .min: r = min(p, q)
        case .max: r = max(p, q)
        else: return internal_trap(it, x, "bad float operation")
        }
        wf32(fp, x.a, r)
        return true
    }
    a := r64(fp, x.b)
    b := r64(fp, x.c)
    r: u64 = 0
    if is_signed_k(k) {
        p := bitcast(i64, a)
        q := bitcast(i64, b)
        switch x.op {
        case .add, .sub, .mul:
            v: i64 = 0
            ok := true
            if k == VK_I64 {
                if x.op == .add { v, ok = add_checked(p, q) } else if x.op == .sub { v, ok = sub_checked(p, q) } else { v, ok = mul_checked(p, q) }
            } else {
                if x.op == .add { v = p + q } else if x.op == .sub { v = p - q } else { v = p * q }
                ok = ext(bitcast(u64, v), k) == bitcast(u64, v)
            }
            if !ok { return overflow_trap(it, x) }
            r = bitcast(u64, v)
        case .div, .rem:
            if q == 0 { return division_trap(it, x, a, false) }
            if q == -1 && a == min_of(k) { return division_trap(it, x, a, true) }
            if x.op == .div { r = bitcast(u64, p / q) } else { r = bitcast(u64, p % q) }
        case .min:
            r = bitcast(u64, min(p, q))
        case .max:
            r = bitcast(u64, max(p, q))
        else:
            r = int_bits_op(x.op, a, b, k)
        }
    } else {
        switch x.op {
        case .add, .sub, .mul:
            v: u64 = 0
            ok := true
            if k == VK_U64 {
                if x.op == .add { v, ok = add_checked(a, b) } else if x.op == .sub { v, ok = sub_checked(a, b) } else { v, ok = mul_checked(a, b) }
            } else if x.op == .sub {
                ok = a >= b
                v = a -% b
            } else {
                if x.op == .add { v = a + b } else { v = a * b }
                ok = ext(v, k) == v
            }
            if !ok { return overflow_trap(it, x) }
            r = v
        case .div, .rem:
            if b == 0 { return division_trap(it, x, a, false) }
            if x.op == .div { r = a / b } else { r = a % b }
        case .min:
            r = min(a, b)
        case .max:
            r = max(a, b)
        else:
            r = int_bits_op(x.op, a, b, k)
        }
    }
    w64(fp, x.a, r)
    return true
}

int_bits_op :: fn(op: XOp, a: u64, b: u64, k: u16) -> u64 {
    switch op {
    case .addw: return ext(a +% b, k)
    case .subw: return ext(a -% b, k)
    case .mulw: return ext(a *% b, k)
    case .and_: return a & b
    case .or_: return a | b
    case .xor: return a ^ b
    else: return 0
    }
}

unop :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    k := x.v
    if k == VK_F64 {
        p := rf64(fp, x.b)
        if x.op == .neg { wf64(fp, x.a, -p) } else { wf64(fp, x.a, abs(p)) }
        return true
    }
    if k == VK_F32 {
        p := rf32(fp, x.b)
        if x.op == .neg { wf32(fp, x.a, -p) } else { wf32(fp, x.a, abs(p)) }
        return true
    }
    a := r64(fp, x.b)
    switch x.op {
    case .lnot:
        w64(fp, x.a, a ^ 1)
    case .not:
        w64(fp, x.a, ext(~a, k))
    case .neg:
        if is_signed_k(k) {
            if a == min_of(k) { return overflow_trap(it, x) }
            w64(fp, x.a, 0 -% a)
        } else {
            if a != 0 { return overflow_trap(it, x) }
            w64(fp, x.a, 0)
        }
    else:
        if is_signed_k(k) {
            if a == min_of(k) { return overflow_trap(it, x) }
            if bitcast(i64, a) < 0 { a = 0 -% a }
        }
        w64(fp, x.a, a)
    }
    return true
}

shift :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    a := r64(fp, x.b)
    n := r64(fp, x.c)
    ck := cast(u16, x.d)
    if (is_signed_k(ck) && bitcast(i64, n) < 0) || n >= kbits(x.v) { return shift_trap(it, x, n, ck) }
    if x.op == .shl {
        w64(fp, x.a, ext(a << n, x.v))
    } else if is_signed_k(x.v) {
        w64(fp, x.a, bitcast(u64, bitcast(i64, a) >> n))
    } else {
        w64(fp, x.a, a >> n)
    }
    return true
}

checked :: unsafe fn(x: XIns, fp: rawptr) {
    a := r64(fp, x.b)
    b := r64(fp, x.c)
    k := x.v
    r: u64 = 0
    ok := true
    if k == VK_I64 {
        p := bitcast(i64, a)
        q := bitcast(i64, b)
        v: i64 = 0
        if x.op == .addc { v, ok = add_checked(p, q) } else if x.op == .subc { v, ok = sub_checked(p, q) } else { v, ok = mul_checked(p, q) }
        r = bitcast(u64, v)
    } else if k == VK_U64 {
        if x.op == .addc { r, ok = add_checked(a, b) } else if x.op == .subc { r, ok = sub_checked(a, b) } else { r, ok = mul_checked(a, b) }
    } else if is_signed_k(k) {
        p := bitcast(i64, a)
        q := bitcast(i64, b)
        v: i64 = 0
        if x.op == .addc { v = p + q } else if x.op == .subc { v = p - q } else { v = p * q }
        r = ext(bitcast(u64, v), k)
        ok = r == bitcast(u64, v)
    } else {
        v: u64 = 0
        if x.op == .addc { v = a + b } else if x.op == .subc { v = a -% b } else { v = a * b }
        r = ext(v, k)
        ok = r == v && !(x.op == .subc && a < b)
    }
    w64(fp, x.a, r)
    w64(fp, x.d, b2u(ok))
}

compare :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    k := x.v
    c := 0      // -1, 0, 1; 2: unordered
    switch k {
    case VK_F64, VK_F32:
        p := 0.0
        q := 0.0
        if k == VK_F64 {
            p = rf64(fp, x.b)
            q = rf64(fp, x.c)
        } else {
            p = cast(f64, rf32(fp, x.b))
            q = cast(f64, rf32(fp, x.c))
        }
        if p < q { c = -1 } else if p > q { c = 1 } else if p == q { c = 0 } else { c = 2 }
    case VK_STR:
        qa := at(fp, x.b)
        qb := at(fp, x.c)
        la := raw.load(u64, raw.offset(qa, 16))
        lb := raw.load(u64, raw.offset(qb, 16))
        if la != lb {
            c = 1
        } else if la > 0 {
            if !check_gen(it, qa, x.e) { return false }
            if !check_gen(it, qb, x.e) { return false }
            pa, oka := ptr(it, raw.load(u64, qa), la)
            pb, okb := ptr(it, raw.load(u64, qb), la)
            if !oka || !okb { return access_trap(it, x) }
            for i in 0..cast(int, la) {
                if raw.load(u8, raw.offset(pa, i)) != raw.load(u8, raw.offset(pb, i)) {
                    c = 1
                    break
                }
            }
        }
    case VK_ANY:
        qa := at(fp, x.b)
        qb := at(fp, x.c)
        if raw.load(u64, qa) != raw.load(u64, qb) || raw.load(u32, raw.offset(qa, 16)) != raw.load(u32, raw.offset(qb, 16)) { c = 1 }
    case VK_REF:
        if r64(fp, x.b) != r64(fp, x.c) { c = 1 }
    case VK_AGG:
        return internal_trap(it, x, "comparison of aggregates")
    else:
        a := r64(fp, x.b)
        b := r64(fp, x.c)
        if is_signed_k(k) {
            if bitcast(i64, a) < bitcast(i64, b) { c = -1 } else if a != b { c = 1 }
        } else {
            if a < b { c = -1 } else if a != b { c = 1 }
        }
    }
    r := false
    switch x.op {
    case .eq: r = c == 0
    case .ne: r = c != 0
    case .lt: r = c == -1
    case .le: r = c == -1 || c == 0
    case .gt: r = c == 1
    else: r = c == 1 || c == 0
    }
    w64(fp, x.a, b2u(r))
    return true
}

// ---- cast (spec §7.9) --------------------------------------------------------------------------

cast_op :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    tt := it.tt
    dt := x.t
    st := x.d
    dc := ir.class(tt, dt)
    sc := ir.class(tt, st)
    if dc == .agg || sc == .agg {
        raw.copy(at(fp, x.a), at(fp, x.b), cast(int, x.c))
        return true
    }
    dk := vk(it, dt)
    sk := vk(it, st)
    if sc == .int_ {
        a := r64(fp, x.b)
        if dc == .float_ {
            if dk == VK_F64 {
                if is_signed_k(sk) { wf64(fp, x.a, cast(f64, bitcast(i64, a))) } else { wf64(fp, x.a, cast(f64, a)) }
            } else {
                if is_signed_k(sk) { wf32(fp, x.a, cast(f32, bitcast(i64, a))) } else { wf32(fp, x.a, cast(f32, a)) }
            }
            return true
        }
        fits := true
        if is_signed_k(sk) && bitcast(i64, a) < 0 {
            fits = is_signed_k(dk) && bitcast(i64, a) >= bitcast(i64, min_of(dk))
        } else if is_signed_k(dk) {
            fits = a <= ~min_of(dk)
        } else {
            fits = a <= ext(0xFFFF_FFFF_FFFF_FFFF, dk)
        }
        bk := types.kind(tt, types.base(tt, dt))
        if !fits { return cast_trap(it, x, a, sk, 0) }
        if bk == .enum_t {
            b := types.base(tt, dt)
            member := false
            for i in 0..types.count(tt, b) {
                if ext(types.member(tt, b, i).value, dk) == a { member = true }
            }
            if !member { return cast_trap(it, x, a, sk, 1) }
        } else if bk == .rune {
            if a > 0x10FFFF || (a >= 0xD800 && a <= 0xDFFF) { return cast_trap(it, x, a, sk, 2) }
        }
        w64(fp, x.a, a)
        return true
    }
    // float source
    v := 0.0
    if sk == VK_F64 { v = rf64(fp, x.b) } else { v = cast(f64, rf32(fp, x.b)) }
    if dc == .float_ {
        if dk == VK_F64 { wf64(fp, x.a, v) } else { wf32(fp, x.a, cast(f32, v)) }
        return true
    }
    if v != v { return float_cast_trap(it, x, v, sk, true) }
    w := kbits(dk)
    if is_signed_k(dk) {
        lim := 1.0
        for i in 0..cast(int, w) - 1 { lim *= 2.0 }
        // (for 64 bits -lim - 1.0 rounds to -lim, itself in range)
        lo_ok := v > -lim - 1.0
        if w == 64 { lo_ok = v >= -lim }
        if !(lo_ok && v < lim) { return float_cast_trap(it, x, v, sk, false) }
        w64(fp, x.a, bitcast(u64, cast(i64, v)))
    } else {
        lim := 1.0
        for i in 0..cast(int, w) { lim *= 2.0 }
        if !(v > -1.0 && v < lim) { return float_cast_trap(it, x, v, sk, false) }
        w64(fp, x.a, cast(u64, v))
    }
    return true
}

check_strb :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    q := at(fp, x.a)
    i := r64(fp, x.b)
    n := raw.load(u64, raw.offset(q, 16))
    if i >= n { return true }
    if !check_gen(it, q, x.e) { return false }
    p, ok := ptr(it, raw.load(u64, q) + i, 1)
    if !ok { return access_trap(it, x) }
    if raw.load(u8, p) & 0xC0 == 0x80 { return strb_trap(it, x, i) }
    return true
}
