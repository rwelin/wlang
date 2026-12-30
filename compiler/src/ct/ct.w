// ct: compile-time execution for the checker (spec §13, docs/ir.md §8).
//
// The checker cannot import `lower` (lower imports check), so it calls
// compile-time execution through check.CtHooks; this module implements
// them.  On the first evaluation it creates the *compile-time module*: an
// IR module of its own with a lowerer in compile-time mode (audits on, no
// instrumentation, a type's id is its type index, `type_id` traps) and an
// interpreter with compile-time reports.  Every evaluation lowers a thunk
// (`lower.thunk` for an expression, `lower.call_thunk` for a call with
// constant arguments) from the checker's annotations as they are at that
// moment, runs it with a step budget and converts the result bytes into a
// checker value (spec §13.3: numbers, bool, rune, enums, Error, strings,
// function values, types, and arrays/structs/optionals/unions of these).
// Functions are lowered when first called; one whose body is not checked
// yet stops the evaluation with status `need` and the checker checks it
// and evaluates again.  The module lives only while checking: the program
// is lowered afresh afterwards, so nothing of compile-time execution
// reaches it except the values the checker stored.
vec    :: import "vec"
types  :: import "types"
ir     :: import "ir"
check  :: import "check"
lower  :: import "lower"
interp :: import "interp"

mem    :: import "std/mem"

pub Ct :: struct {
    a:      *Allocator
    sys:    *System
    m:      ?*ir.Module         // created on the first evaluation
    lw:     ?*lower.Lowerer
    it:     ?*interp.Interp
    pub evals: int              // evaluations (for --stats)
}

pub init :: fn(a: *Allocator, sys: *System) -> Ct {
    return Ct.{ a = a, sys = sys }
}

pub hooks :: fn(x: *Ct) -> check.CtHooks {
    return check.CtHooks.{ ctx = to_any(x), eval = eval_cb }
}

pub release :: fn(x: *Ct) {
    if it := x.it {
        interp.release(it)
        mem.free(x.a, it)
    }
    if lw := x.lw {
        lower.release(lw)
        mem.free(x.a, lw)
    }
    if m := x.m {
        ir.release(m)
        mem.free(x.a, m)
    }
    x.it = none
    x.lw = none
    x.m = none
}

start :: fn(x: *Ct, c: *check.Checker) {
    m, e1 := mem.new(x.a, ir.init(x.a, &c.tt))
    if e1 != ok { panic("out of memory") }
    lw, e2 := mem.new(x.a, lower.init_ct(c, m, x.a))
    if e2 != ok { panic("out of memory") }
    it, e3 := mem.new(x.a, interp.init(x.a, m, c.prog, c.names, x.sys, to_any(lw), lower.lower_cb))
    if e3 != ok { panic("out of memory") }
    it.ct = true
    it.nodetail = check.nodetail_type(c)
    x.m = m
    x.lw = lw
    x.it = it
}

eval_cb :: fn(ctx: any, c: *check.Checker, q: *check.CtQuery) -> check.CtStatus {
    x := from_any(Ct, ctx)
    if x.it == none { start(x, c) }
    x.evals += 1
    lw := unwrap(x.lw)
    it := unwrap(x.it)
    m := unwrap(x.m)
    g: u32 = 0
    if q.kind == .expr {
        g = lower.thunk(lw, q.file, q.node, q.ty)
    } else {
        g = lower.call_thunk(lw, q.fn_, q.args, q.ty)
    }
    it.steps = q.steps
    st := interp.call_func(it, g, []u8.{})
    if st == .ok {
        v, ok_ := to_val(x, c, interp.result(it), 0, q.ty)
        if !ok_ { return .refs }
        q.val = v
        return .ok
    }
    q.report = interp.trap_report(it)
    if it.incomplete != 0 {
        // a type query needs a type whose definition depends on this evaluation
        it.incomplete = 0
        interp.reset(it)
        return .incomplete
    }
    if st == .step_limit {
        interp.reset(it)
        return .steps
    }
    if st == .unsupported {
        interp.reset(it)
        return .failed
    }
    // the location of the trap, for E0904 / E0905
    site := m.sites.items[cast(int, it.trap_site)]
    q.efile = site.file
    q.eoff = site.off
    need := it.need
    interp.reset(it)
    if need != 0 && cast(int, need) < m.funcs.n {
        fu := m.funcs.items[cast(int, need)]
        if fu.flags & ir.IRF_FOREIGN != 0 { return .foreign }
        if fu.cfn >= 0 && c.fns.items[fu.cfn].flags & check.F_DONE == 0 {
            q.need = fu.cfn
            return .need
        }
        return .failed
    }
    if site.kind == .ct_type_id { return .type_id }
    return .trap
}

// ---- results → checker values (spec §13.3) ---------------------------------------------------

get :: fn(b: []u8, at: int, n: int) -> u64 {
    x: u64 = 0
    if at + n > len(b) { return 0 }
    for i in 0..n { x |= cast(u64, b[at + i]) << cast(u64, 8 * i) }
    return x
}

// The value of type t whose bytes start at b[at] (the target layout);
// false if it cannot be a compile-time value of the program (it contains
// references, or a function value that is not a checker function).
to_val :: fn(x: *Ct, c: *check.Checker, b: []u8, at: int, t: u32) -> (u32, bool) {
    tt := &c.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .rune, .enum_t:
        n := ir.int_bits(tt, t)
        v := get(b, at, n / 8)
        if ir.int_signed(tt, t) && n < 64 && (v >> cast(u64, n - 1)) & 1 == 1 { v |= ~((cast(u64, 1) << cast(u64, n)) - 1) }
        return check.mk_val(c, check.Val.{ kind = .int_, ty = t, bits = v }), true
    case .f32:
        f := cast(f64, bitcast(f32, truncate(u32, get(b, at, 4))))
        return check.mk_val(c, check.Val.{ kind = .float_, ty = t, bits = bitcast(u64, f) }), true
    case .f64:
        return check.mk_val(c, check.Val.{ kind = .float_, ty = t, bits = get(b, at, 8) }), true
    case .error_val:
        e := cast(int, get(b, at, 4))
        lw := unwrap(x.lw)
        if e >= lw.err_sym.n { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .err_, ty = t, bits = cast(u64, lw.err_sym.items[e]) }), true
    case .type_val:
        return check.mk_val(c, check.Val.{ kind = .type_, ty = types.T_TYPE, bits = get(b, at, 4) }), true
    case .func:
        fi := code_func(x, get(b, at, 8))
        if fi < 0 { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .fn_, ty = t, bits = cast(u64, fi) }), true
    case .string:
        addr := get(b, at, 8)
        n := get(b, at + 16, 8)
        bytes, ok_ := interp.view(unwrap(x.it), addr, n)
        if !ok_ { return 0, false }
        return check.mk_str(c, t, bytes), true
    case .opt:
        et := types.get(tt, bt).elem
        switch ir.opt_niche(tt, bt) {
        case 1:
            if get(b, at, 8) == 0 { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        case 2:
            if get(b, at + 16, 8) == 0xFFFF_FFFF_FFFF_FFFF { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        else:
            if get(b, at + cast(int, ir.size(tt, et)), 1) == 0 { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        }
        v, ok_ := to_val(x, c, b, at, et)
        if !ok_ { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .opt_some, ty = t, a = v }), true
    case .array:
        et := types.get(tt, bt).elem
        es := cast(int, ir.size(tt, et))
        n := cast(int, types.get(tt, bt).len)
        elems := vec.make(u32, x.a, n + 1)
        defer vec.free_slice(x.a, elems)
        for i in 0..n {
            v, ok_ := to_val(x, c, b, at + i * es, et)
            if !ok_ { return 0, false }
            elems[i] = v
        }
        return check.mk_agg(c, t, elems[..n]), true
    case .struct_t:
        n := types.count(tt, bt)
        elems := vec.make(u32, x.a, n + 1)
        defer vec.free_slice(x.a, elems)
        for i in 0..n {
            fd := types.field(tt, bt, i).*
            v, ok_ := to_val(x, c, b, at + cast(int, fd.off), fd.ty)
            if !ok_ { return 0, false }
            elems[i] = v
        }
        return check.mk_agg(c, t, elems[..n]), true
    case .union_t:
        vi := get(b, at, ir.union_tag_size(tt, bt))
        if vi >= cast(u64, types.count(tt, bt)) { return 0, false }
        vt := types.variant(tt, bt, cast(int, vi)).ty
        p: u32 = 0
        if vt != 0 {
            v, ok_ := to_val(x, c, b, at + cast(int, ir.union_payload_off(tt, bt)), vt)
            if !ok_ { return 0, false }
            p = v
        }
        return check.mk_val(c, check.Val.{ kind = .union_, ty = t, bits = vi, a = p }), true
    else:
        return 0, false
    }
}

// The checker function of code address v (-1: none).
code_func :: fn(x: *Ct, v: u64) -> int {
    if v >> 32 != 1 { return -1 }
    f := v & 0xFFFF_FFFF
    m := unwrap(x.m)
    if f >= cast(u64, m.funcs.n) { return -1 }     // also host functions (HOSTBIT)
    return m.funcs.items[cast(int, f)].cfn
}
